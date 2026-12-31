import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  Check,
  Copy,
  Download,
  FileJson,
  FolderOpen,
  Layers,
  Monitor,
  Palette,
  Plus,
  RotateCcw,
  Settings2,
  ShieldCheck,
  SlidersHorizontal,
  Smartphone,
  Terminal,
  Trash2,
  Upload,
} from 'lucide-react';
import {
  ANDROID_VERSION,
  AUDIO_CODEC_OPTIONS,
  AppSettings,
  AudioCodec,
  ContainerType,
  ConvertPolicy,
  DEFAULT_SETTINGS,
  ENGINE_VERSION,
  PLATFORM_VERSION,
  ProfileItem,
  STUDIO_VERSION,
  SponsorBlockMode,
  buildOutputPathPreview,
  buildYtDlpCommand,
  cleanVideoTitle,
  getAudioBitrateOptions,
  getAudioCodecLabel,
  getMergedProfiles,
  getPolicyLabel,
} from './types';
import {
  APP_ICONS,
  AppIconId,
  AppIconPreview,
  downloadIconAsIco,
  downloadIconAsSvg,
  getAppIcon,
} from './icons';
import {
  downloaderBase64,
  downloaderBytes,
  studioBase64,
  studioBytes,
} from 'virtual:bat-scripts';

type TabKey = 'app' | 'android' | 'icons' | 'profiles' | 'builder' | 'settings';

const STORAGE_KEY = 'kachaem_settings_v2026_2';

const NAV_ITEMS: { key: TabKey; label: string; icon: React.ComponentType<{ className?: string }> }[] = [
  { key: 'app', label: 'Приложение', icon: Monitor },
  { key: 'android', label: 'Android APK', icon: Smartphone },
  { key: 'icons', label: 'Иконки (10)', icon: Palette },
  { key: 'profiles', label: 'Профили', icon: Layers },
  { key: 'builder', label: 'Конструктор', icon: Terminal },
  { key: 'settings', label: 'Настройки и ТВ', icon: Settings2 },
];

const TAB_TITLES: Record<TabKey, string> = {
  app: 'Windows и консольная версия',
  android: 'Android приложение и сборка APK',
  icons: 'Выбор иконки «Качаем»',
  profiles: 'Профили устройств',
  builder: 'Конструктор команды',
  settings: 'Настройки и PS50C490',
};

function loadStoredSettings(): AppSettings {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return DEFAULT_SETTINGS;
    const parsed = JSON.parse(raw) as Partial<AppSettings>;
    return {
      ...DEFAULT_SETTINGS,
      ...parsed,
      ProfileOverrides: parsed.ProfileOverrides || {},
      CustomProfiles: Array.isArray(parsed.CustomProfiles) ? parsed.CustomProfiles : [],
      AutoUpdateTools: parsed.AutoUpdateTools !== false,
      BgProxySearch: parsed.BgProxySearch !== false,
      AutoMihomoLifecycle: parsed.AutoMihomoLifecycle !== false,
      SkipMihomoOnVpn: parsed.SkipMihomoOnVpn !== false,
      AppIconId: parsed.AppIconId || 'compass_k',
      LinkActionMode: parsed.LinkActionMode === 'prompt' ? 'prompt' : 'auto',
      SubfolderTemplate: typeof parsed.SubfolderTemplate === 'string' ? parsed.SubfolderTemplate : '{channel}',
      FilenameTemplate: parsed.FilenameTemplate || '{date} - {title}',
      CleanTitle: parsed.CleanTitle !== false,
    };
  } catch {
    return DEFAULT_SETTINGS;
  }
}

function triggerDownloadUrl(url: string, filename: string) {
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  a.rel = 'noopener';
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
}

function downloadBase64Bat(base64: string, filename: string): number {
  const binary = window.atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  const blob = new Blob([bytes], { type: 'application/octet-stream' });
  const url = URL.createObjectURL(blob);
  triggerDownloadUrl(url, filename);
  window.setTimeout(() => URL.revokeObjectURL(url), 2500);
  return bytes.length;
}

function formatKb(bytes: number): string {
  return `${Math.round(bytes / 1024)} КБ`;
}

const inputCls =
  'w-full bg-white border border-slate-300 rounded-lg px-3 py-2 text-sm text-slate-900 placeholder:text-slate-400 focus:outline-none focus:border-blue-600 focus:ring-2 focus:ring-blue-600/15 disabled:bg-slate-100 disabled:text-slate-400 transition-colors';

export function App() {
  const [tab, setTab] = useState<TabKey>('app');
  const [settings, setSettings] = useState<AppSettings>(() => loadStoredSettings());
  const [notice, setNotice] = useState<string>('');
  const [copiedKey, setCopiedKey] = useState<string>('');
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  // Profiles editor state
  const [editingId, setEditingId] = useState<string>('legacy_tv_x264');
  const [newName, setNewName] = useState('');
  const [newHeight, setNewHeight] = useState(1080);
  const [newFps, setNewFps] = useState(30);
  const [newPolicy, setNewPolicy] = useState<ConvertPolicy>('if_needed');
  const [newCont, setNewCont] = useState<ContainerType>('mkv');
  const [newLimit, setNewLimit] = useState(0);
  const [newAudioCodec, setNewAudioCodec] = useState<AudioCodec>('auto');
  const [newAudioBitrate, setNewAudioBitrate] = useState<number>(0);
  const [newArgs, setNewArgs] = useState('');

  // Command builder state
  const [bUrl, setBUrl] = useState('https://www.youtube.com/watch?v=dQw4w9WgXcQ');
  const [bPlaylist, setBPlaylist] = useState(false);
  const [bProfileId, setBProfileId] = useState<string>(settings.ActiveProfile);
  const [bSection, setBSection] = useState('');
  const [bChapters, setBChapters] = useState(false);
  const [bSponsor, setBSponsor] = useState<SponsorBlockMode>(settings.SponsorBlockMode);
  const [bArchive, setBArchive] = useState<boolean>(settings.UseArchive);
  const [bSubs, setBSubs] = useState<boolean>(settings.EmbedSubs);
  const [bThumb, setBThumb] = useState<boolean>(settings.EmbedThumbnail);
  const [bMeta, setBMeta] = useState<boolean>(settings.EmbedMetadata);
  const [bExtra, setBExtra] = useState('');
  const [sampleDirtyTitle, setSampleDirtyTitle] = useState('🔥 Куда исчезли рыцарские ордена? #история #shorts [HD]');

  const profiles = useMemo(() => getMergedProfiles(settings), [settings]);
  const activeProfile = useMemo(
    () => profiles.find((p) => p.Id === settings.ActiveProfile) || profiles[0],
    [profiles, settings.ActiveProfile]
  );
  const editingProfile = useMemo(
    () => profiles.find((p) => p.Id === editingId) || profiles[0],
    [profiles, editingId]
  );
  const builderProfile = useMemo(
    () => profiles.find((p) => p.Id === bProfileId) || activeProfile,
    [profiles, bProfileId, activeProfile]
  );

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(settings));
    } catch {
      // ignore storage quota errors
    }
  }, [settings]);

  const showToast = (msg: string) => {
    setNotice(msg);
    window.setTimeout(() => setNotice((prev) => (prev === msg ? '' : prev)), 2600);
  };

  const updateSettings = (patch: Partial<AppSettings>) => {
    setSettings((prev) => {
      const next: AppSettings = { ...prev, ...patch };
      if (next.ProxyMode === 'mihomo_sub') {
        next.CookieMode = 'none';
        next.CookieFile = '';
        next.CookieBrowser = '';
      }
      return next;
    });
  };

  const handleDownloadBat = (kind: 'studio' | 'downloader') => {
    try {
      const filename = kind === 'studio' ? 'youtube_tv_studio.bat' : 'youtube_tv_downloader.bat';
      const b64 = kind === 'studio' ? studioBase64 : downloaderBase64;
      const byteLen = downloadBase64Bat(b64, filename);
      showToast(`Скачан ${filename} (${formatKb(byteLen)})`);
    } catch {
      showToast('Не удалось сформировать файл для скачивания');
    }
  };

  const exportSettingsJson = () => {
    const blob = new Blob([JSON.stringify(settings, null, 2)], { type: 'application/json;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    triggerDownloadUrl(url, 'youtube_tv_settings.json');
    window.setTimeout(() => URL.revokeObjectURL(url), 2500);
    showToast('Файл youtube_tv_settings.json сохранён');
  };

  const importSettingsJson = (file: File) => {
    const reader = new FileReader();
    reader.onload = () => {
      try {
        const parsed = JSON.parse(String(reader.result || '{}')) as Partial<AppSettings>;
        const next: AppSettings = {
          ...DEFAULT_SETTINGS,
          ...parsed,
          ProfileOverrides: parsed.ProfileOverrides || {},
          CustomProfiles: Array.isArray(parsed.CustomProfiles) ? parsed.CustomProfiles : [],
          AutoUpdateTools: parsed.AutoUpdateTools !== false,
          BgProxySearch: parsed.BgProxySearch !== false,
          AutoMihomoLifecycle: parsed.AutoMihomoLifecycle !== false,
          SkipMihomoOnVpn: parsed.SkipMihomoOnVpn !== false,
          AppIconId: parsed.AppIconId || 'compass_k',
          LinkActionMode: parsed.LinkActionMode === 'prompt' ? 'prompt' : 'auto',
          SubfolderTemplate: typeof parsed.SubfolderTemplate === 'string' ? parsed.SubfolderTemplate : '{channel}',
          FilenameTemplate: parsed.FilenameTemplate || '{date} - {title}',
          CleanTitle: parsed.CleanTitle !== false,
        };
        if (next.ProxyMode === 'mihomo_sub') {
          next.CookieMode = 'none';
          next.CookieFile = '';
          next.CookieBrowser = '';
        }
        setSettings(next);
        setBProfileId(next.ActiveProfile);
        setBSponsor(next.SponsorBlockMode);
        setBArchive(next.UseArchive);
        setBSubs(next.EmbedSubs);
        setBThumb(next.EmbedThumbnail);
        setBMeta(next.EmbedMetadata);
        showToast('Настройки импортированы');
      } catch {
        showToast('Не удалось прочитать JSON-файл');
      }
    };
    reader.readAsText(file, 'utf-8');
  };

  const copyText = async (text: string, key: string) => {
    try {
      await navigator.clipboard.writeText(text);
      setCopiedKey(key);
      window.setTimeout(() => setCopiedKey((prev) => (prev === key ? '' : prev)), 1800);
    } catch {
      showToast('Не удалось скопировать в буфер');
    }
  };

  const updateProfileField = (
    prof: ProfileItem,
    patch: Partial<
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
  ) => {
    if (prof.BuiltIn) {
      setSettings((prev) => {
        const next: AppSettings = {
          ...prev,
          ProfileOverrides: {
            ...prev.ProfileOverrides,
            [prof.Id]: {
              ...(prev.ProfileOverrides?.[prof.Id] || {}),
              ...patch,
            },
          },
        };
        if (prof.Id === 'legacy_tv_x264') {
          if (patch.OutputContainer === 'mkv' || patch.OutputContainer === 'mp4') {
            next.LegacyTvContainer = patch.OutputContainer;
          }
          if (typeof patch.MaxFileGB === 'number') {
            next.LegacyTvMaxGB = patch.MaxFileGB;
          }
        }
        return next;
      });
    } else {
      setSettings((prev) => ({
        ...prev,
        CustomProfiles: prev.CustomProfiles.map((cp) => {
          if (cp.Id !== prof.Id) return cp;
          const updated = { ...cp, ...patch };
          updated.TvMode = !updated.AudioOnly && updated.ConvertPolicy !== 'never';
          updated.StrictMaxSize = updated.MaxFileGB > 0;
          return updated;
        }),
      }));
    }
  };

  const createCustomProfile = () => {
    const trimmed = newName.trim();
    if (!trimmed) {
      showToast('Введите название профиля');
      return;
    }
    const isAudio = newCont === 'mp3' || newCont === 'm4a';
    const created: ProfileItem = {
      Id: `custom_${Math.random().toString(36).slice(2, 8)}`,
      Name: trimmed,
      BuiltIn: false,
      TargetHeight: isAudio ? 0 : newHeight,
      MaxFps: isAudio ? 0 : newFps,
      RequireH264: newCont === 'mp4',
      ConvertPolicy: isAudio ? 'never' : newPolicy,
      TvMode: !isAudio && newPolicy !== 'never',
      EncoderMode: 'auto',
      CpuPreset: 'veryfast',
      CodecVariant: '',
      SegFormat: 'ts',
      OutputContainer: newCont,
      MaxBitrateKbps: 0,
      MaxFileGB: Math.max(0, newLimit),
      StrictMaxSize: newLimit > 0,
      AudioOnly: isAudio,
      AudioFormat: isAudio ? newCont : 'mp3',
      AudioCodec: isAudio ? 'auto' : newAudioCodec,
      AudioBitrate: isAudio ? 0 : newAudioBitrate,
      CustomArgs: newArgs.trim(),
      Notes: isAudio
        ? `Аудио ${newCont.toUpperCase()} с обложкой и тегами`
        : `${newHeight > 0 ? `${newHeight}p` : 'МАКС'} · ${newFps > 0 ? `${newFps} fps` : 'любой FPS'} · ${newCont.toUpperCase()} · ${getAudioCodecLabel(newAudioCodec, newAudioBitrate)}`,
    };
    setSettings((prev) => ({
      ...prev,
      CustomProfiles: [...prev.CustomProfiles, created],
      ActiveProfile: created.Id,
    }));
    setEditingId(created.Id);
    setBProfileId(created.Id);
    setNewName('');
    setNewArgs('');
    showToast(`Профиль «${created.Name}» создан`);
  };

  const deleteCustomProfile = (id: string) => {
    setSettings((prev) => ({
      ...prev,
      CustomProfiles: prev.CustomProfiles.filter((p) => p.Id !== id),
      ActiveProfile: prev.ActiveProfile === id ? 'legacy_tv_x264' : prev.ActiveProfile,
    }));
    if (editingId === id) setEditingId('legacy_tv_x264');
    if (bProfileId === id) setBProfileId('legacy_tv_x264');
    showToast('Профиль удалён');
  };

  const generatedCmd = useMemo(
    () =>
      buildYtDlpCommand({
        url: bUrl,
        isPlaylist: bPlaylist,
        profile: builderProfile,
        settings,
        sectionRange: bSection,
        splitChapters: bChapters,
        sponsorBlock: bSponsor,
        useArchive: bArchive,
        embedSubs: bSubs,
        embedThumbnail: bThumb,
        embedMetadata: bMeta,
        extraArgs: bExtra,
      }),
    [bUrl, bPlaylist, builderProfile, settings, bSection, bChapters, bSponsor, bArchive, bSubs, bThumb, bMeta, bExtra]
  );

  return (
    <div className="min-h-screen bg-[#f4f6fa] text-slate-900 flex flex-col lg:flex-row">
      {/* Light Sidebar */}
      <aside className="w-full lg:w-[252px] shrink-0 bg-white border-b lg:border-b-0 lg:border-r border-slate-200 flex flex-col">
        <div className="px-5 h-16 flex items-center gap-3 border-b border-slate-200">
          <AppIconPreview id={settings.AppIconId} size={30} className="rounded-lg" />
          <div className="min-w-0 leading-tight">
            <div className="text-[15px] font-bold tracking-tight text-slate-900 truncate">Качаем</div>
            <div className="text-[11px] text-slate-500 font-mono">v{PLATFORM_VERSION}</div>
          </div>
        </div>

        <nav className="p-3 flex lg:flex-col gap-1 overflow-x-auto lg:overflow-visible flex-1">
          {NAV_ITEMS.map(({ key, label, icon: Icon }) => {
            const active = tab === key;
            return (
              <button
                key={key}
                type="button"
                onClick={() => setTab(key)}
                className={`flex items-center gap-3 px-3.5 py-2.5 rounded-lg text-sm font-medium transition-colors whitespace-nowrap shrink-0 cursor-pointer ${
                  active
                    ? 'bg-blue-50 text-blue-700'
                    : 'text-slate-600 hover:text-slate-900 hover:bg-slate-100'
                }`}
              >
                <Icon className="w-4 h-4 shrink-0" />
                <span>{label}</span>
              </button>
            );
          })}
        </nav>

        <div className="hidden lg:block px-5 py-4 border-t border-slate-200 text-xs text-slate-500 space-y-1.5 tabular-nums">
          <div className="text-slate-800 font-semibold truncate">{activeProfile.Name}</div>
          <div>
            <span>Win {STUDIO_VERSION}</span>
            <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
            <span>CLI {ENGINE_VERSION}</span>
            <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
            <span>APK {ANDROID_VERSION}</span>
          </div>
          <div>
            <span>{profiles.length} профилей</span>
            <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
            <span>{settings.AutoUpdateTools ? 'автообновл. вкл.' : 'обновл. вручную'}</span>
          </div>
        </div>
      </aside>

      {/* Main workspace */}
      <div className="flex-1 min-w-0 flex flex-col">
        <header className="h-16 px-6 lg:px-8 border-b border-slate-200 flex items-center justify-between gap-8 bg-white sticky top-0 z-20">
          <div className="flex items-center gap-2 text-sm min-w-0">
            <span className="text-slate-400 hidden sm:inline whitespace-nowrap">Качаем</span>
            <span className="text-slate-300 hidden sm:inline" aria-hidden="true">/</span>
            <h1 className="text-slate-900 font-semibold truncate whitespace-nowrap">{TAB_TITLES[tab]}</h1>
          </div>

          <div className="flex items-center gap-3 shrink-0">
            <button
              type="button"
              onClick={exportSettingsJson}
              className="hidden sm:inline-flex items-center gap-2 px-3.5 py-2 rounded-lg text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 transition-colors whitespace-nowrap shrink-0 cursor-pointer"
            >
              <FileJson className="w-3.5 h-3.5" />
              Экспорт JSON
            </button>
            <button
              type="button"
              onClick={() => handleDownloadBat('studio')}
              className="inline-flex items-center gap-2 px-4 py-2 rounded-lg text-xs font-semibold text-white bg-blue-600 hover:bg-blue-700 transition-colors whitespace-nowrap shrink-0 cursor-pointer"
            >
              <Download className="w-3.5 h-3.5" />
              Скачать Качаем
            </button>
          </div>
        </header>

        <main className="flex-1 px-6 lg:px-8 py-8 max-w-[1140px] w-full space-y-8">
          {/* TAB 1: APP LAUNCH HUB */}
          {tab === 'app' && (
            <>
              <section className="space-y-4">
                <h2 className="text-2xl sm:text-3xl font-bold tracking-tight text-slate-900 max-w-2xl" style={{ textWrap: 'balance' }}>
                  «Качаем» — три синхронные версии на одной основе
                </h2>
                <p className="text-sm sm:text-[15px] text-slate-600 max-w-2xl leading-relaxed">
                  Windows-приложение (нативный WPF без браузера), консольный скрипт и Android APK развиваются вместе: единые профили, проверка железа и возможностей устройства, самопроверка компонентов, автоматический запуск и остановка Mihomo под очередь загрузок.
                </p>

                <div className="pt-2 flex flex-wrap gap-3">
                  <button
                    type="button"
                    onClick={() => handleDownloadBat('studio')}
                    className="inline-flex items-center gap-2 px-5 py-2.5 rounded-lg text-sm font-semibold text-white bg-blue-600 hover:bg-blue-700 transition-colors whitespace-nowrap cursor-pointer"
                  >
                    <Monitor className="w-4 h-4" />
                    Качаем для Windows {STUDIO_VERSION} ({formatKb(studioBytes)})
                  </button>
                  <button
                    type="button"
                    onClick={() => handleDownloadBat('downloader')}
                    className="inline-flex items-center gap-2 px-5 py-2.5 rounded-lg text-sm font-medium text-slate-800 bg-white border border-slate-300 hover:bg-slate-50 transition-colors whitespace-nowrap cursor-pointer"
                  >
                    <Terminal className="w-4 h-4" />
                    Консольный скрипт {ENGINE_VERSION} ({formatKb(downloaderBytes)})
                  </button>
                  <button
                    type="button"
                    onClick={() => setTab('android')}
                    className="inline-flex items-center gap-2 px-5 py-2.5 rounded-lg text-sm font-medium text-blue-700 bg-blue-50 border border-blue-200 hover:bg-blue-100 transition-colors whitespace-nowrap cursor-pointer"
                  >
                    <Smartphone className="w-4 h-4" />
                    Android APK {ANDROID_VERSION}
                  </button>
                </div>
                <p className="text-xs text-slate-500">
                  Релиз платформы: <span className="font-mono">{PLATFORM_VERSION}</span> · Выбранная иконка: #5 «{getAppIcon(settings.AppIconId).name}» (в разделе «Иконки» доступно 10 вариантов).
                </p>
              </section>

              <section className="grid grid-cols-1 md:grid-cols-3 gap-6">
                <div className="bg-white border border-slate-200 rounded-xl p-6 space-y-3">
                  <div className="text-xs text-slate-500">
                    <span>Windows (WPF)</span>
                    <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                    <span className="font-mono">v{STUDIO_VERSION}</span>
                    <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                    <span className="font-mono tabular-nums">{formatKb(studioBytes)}</span>
                  </div>
                  <h3 className="text-lg font-semibold text-slate-900">youtube_tv_studio.bat</h3>
                  <p className="text-sm text-slate-600 leading-relaxed">
                    Автономная светлая программа без браузеров. Включает собственную иконку, проверку железа, самопроверку с инструкциями, авто-запуск/остановку Mihomo, профили и расширенные опции загрузки.
                  </p>
                </div>

                <div className="bg-white border border-slate-200 rounded-xl p-6 space-y-3">
                  <div className="text-xs text-slate-500">
                    <span>Консольная версия</span>
                    <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                    <span className="font-mono">{ENGINE_VERSION}</span>
                    <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                    <span className="font-mono tabular-nums">{formatKb(downloaderBytes)}</span>
                  </div>
                  <h3 className="text-lg font-semibold text-slate-900">youtube_tv_downloader.bat</h3>
                  <p className="text-sm text-slate-600 leading-relaxed">
                    Параллельный консольный движок с проверкой CPU/RAM/GPU/диска, выбором потоков клавишей L, автоподбором серверов Mihomo (cookies принудительно отключены) и общей папкой tools.
                  </p>
                </div>

                <div className="bg-white border border-slate-200 rounded-xl p-6 space-y-3">
                  <div className="text-xs text-slate-500">
                    <span>Android (Compose + CI)</span>
                    <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                    <span className="font-mono">v{ANDROID_VERSION}</span>
                  </div>
                  <h3 className="text-lg font-semibold text-slate-900">Качаем APK</h3>
                  <p className="text-sm text-slate-600 leading-relaxed">
                    Фоновая служба 100%, перехват ссылок «Поделиться», поддержка торрентов (magnet и .torrent только на Android), проверка железа, самопроверка разрешений и автосборка APK через GitHub Actions.
                  </p>
                </div>
              </section>

              <section className="bg-white border border-slate-200 rounded-xl p-6 flex flex-col sm:flex-row gap-5 items-start sm:items-center justify-between">
                <div className="flex items-start gap-4">
                  <AppIconPreview id={settings.AppIconId} size={52} className="rounded-xl" />
                  <div className="space-y-1">
                    <h3 className="text-base font-semibold text-slate-900">Почему раньше у Windows была стандартная иконка?</h3>
                    <p className="text-sm text-slate-600 leading-relaxed max-w-2xl">
                      Файлы <span className="font-mono text-slate-800">.bat</span> в Windows всегда отображают стандартный значок сценария, а прошлое окно WPF не задавало <span className="font-mono text-slate-800">Window.Icon</span> и ярлык не имел собственного <span className="font-mono text-slate-800">.ico</span>. В версии <span className="font-mono">2.2</span> приложение само создаёт <span className="font-mono text-slate-800">tools\kachaem.ico</span>, назначает его на окно и в ярлык рабочего стола.
                    </p>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={() => setTab('icons')}
                  className="inline-flex items-center gap-2 px-4 py-2 rounded-lg text-sm font-medium text-slate-800 bg-white border border-slate-300 hover:bg-slate-50 whitespace-nowrap shrink-0 cursor-pointer"
                >
                  <Palette className="w-4 h-4" />
                  Выбрать из 10 иконок
                </button>
              </section>

              <section className="bg-white border border-slate-200 rounded-xl p-6 space-y-4">
                <h3 className="text-base font-semibold text-slate-900">Автоматически устанавливаемые компоненты</h3>
                <div className="overflow-x-auto">
                  <table className="w-full text-sm border-collapse">
                    <thead>
                      <tr className="text-left text-xs text-slate-500 border-b border-slate-200">
                        <th className="py-2.5 pr-4 font-medium">Программа</th>
                        <th className="py-2.5 pr-4 font-medium">Источник обновлений</th>
                        <th className="py-2.5 pr-4 font-medium">Назначение</th>
                        <th className="py-2.5 font-medium">Куда ставится</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100 text-slate-700 tabular-nums">
                      <tr>
                        <td className="py-3 pr-4 font-semibold text-slate-900 font-mono">yt-dlp.exe</td>
                        <td className="py-3 pr-4 font-mono text-xs text-slate-500">yt-dlp/yt-dlp (Releases + Nightly)</td>
                        <td className="py-3 pr-4 text-slate-600">Загрузка видео, плейлистов, аудио, субтитров</td>
                        <td className="py-3 font-mono text-xs text-slate-500">tools\yt-dlp.exe</td>
                      </tr>
                      <tr>
                        <td className="py-3 pr-4 font-semibold text-slate-900 font-mono">ffmpeg / ffprobe</td>
                        <td className="py-3 pr-4 font-mono text-xs text-slate-500">GyanD/codexffmpeg (essentials_build)</td>
                        <td className="py-3 pr-4 text-slate-600">Сборка MKV/MP4, ремонт PS50C490, конвертация</td>
                        <td className="py-3 font-mono text-xs text-slate-500">tools\ffmpeg.exe</td>
                      </tr>
                      <tr>
                        <td className="py-3 pr-4 font-semibold text-slate-900 font-mono">deno.exe</td>
                        <td className="py-3 pr-4 font-mono text-xs text-slate-500">denoland/deno (Windows x64)</td>
                        <td className="py-3 pr-4 text-slate-600">JS-среда для расшифровки потоков YouTube</td>
                        <td className="py-3 font-mono text-xs text-slate-500">tools\deno.exe</td>
                      </tr>
                    </tbody>
                  </table>
                </div>
              </section>

              <section className="bg-white border border-slate-200 rounded-xl p-6 space-y-5">
                <h3 className="text-base font-semibold text-slate-900">Как запустить</h3>
                <div className="grid grid-cols-1 md:grid-cols-3 gap-6 text-sm">
                  <div className="space-y-1.5">
                    <div className="text-xs text-slate-400 font-mono tabular-nums">01</div>
                    <div className="font-semibold text-slate-900">Сохраните в отдельную папку</div>
                    <p className="text-slate-600 leading-relaxed">
                      Положите <span className="font-mono text-slate-800">youtube_tv_studio.bat</span> в любую папку (или рядом с существующей папкой <span className="font-mono text-slate-800">tools</span> и консольным скриптом).
                    </p>
                  </div>
                  <div className="space-y-1.5">
                    <div className="text-xs text-slate-400 font-mono tabular-nums">02</div>
                    <div className="font-semibold text-slate-900">Запустите двойным кликом</div>
                    <p className="text-slate-600 leading-relaxed">
                      Откроется светлое настольное окно без консоли и без браузера. Программа сама проверит версии yt-dlp, ffmpeg и deno и доустановит недостающие.
                    </p>
                  </div>
                  <div className="space-y-1.5">
                    <div className="text-xs text-slate-400 font-mono tabular-nums">03</div>
                    <div className="font-semibold text-slate-900">Создайте ярлык (по желанию)</div>
                    <p className="text-slate-600 leading-relaxed">
                      В разделе «Инструменты ТВ» нажмите «Создать ярлык на рабочем столе» — запускайте приложение как обычную программу Windows.
                    </p>
                  </div>
                </div>
              </section>
            </>
          )}

          {/* TAB: ANDROID APK & GITHUB ACTIONS */}
          {tab === 'android' && (
            <>
              <section className="bg-white border border-slate-200 rounded-xl p-6 space-y-4">
                <div className="flex flex-wrap items-center justify-between gap-4">
                  <div className="space-y-1">
                    <div className="text-xs text-slate-500 font-mono">
                      android/ · Kotlin + Jetpack Compose Material 3 · v{ANDROID_VERSION}
                    </div>
                    <h2 className="text-xl font-bold text-slate-900">«Качаем» для Android с автосборкой APK в GitHub</h2>
                  </div>
                  <span className="inline-flex items-center gap-1.5 px-3 py-1 rounded-full bg-emerald-50 text-emerald-700 text-xs font-semibold">
                    <ShieldCheck className="w-3.5 h-3.5" />
                    Синхронно с Windows и CLI
                  </span>
                </div>
                <p className="text-sm text-slate-600 leading-relaxed max-w-3xl">
                  Проект лежит в папке <span className="font-mono text-slate-800">android/</span>, а сценарий сборки — в <span className="font-mono text-slate-800">.github/workflows/build-android-apk.yml</span>. После синхронизации GitHub Actions автоматически собирает готовый <span className="font-mono text-slate-800">kachaem-android-v1.9.apk</span> (со встроенным ядром Mihomo) вместе с <span className="font-mono text-slate-800">update.json</span> для автообновления поверх предыдущей версии в GitHub Releases.
                </p>

                <div className="grid grid-cols-1 md:grid-cols-2 gap-4 pt-2">
                  <div className="p-4 rounded-lg bg-slate-50 border border-slate-200 space-y-1.5">
                    <div className="text-sm font-semibold text-slate-900">100% фоновая работа</div>
                    <p className="text-xs text-slate-600 leading-relaxed">
                      Foreground Service (dataSync) с постоянным уведомлением прогресса, кнопками Пауза/Отмена, WakeLock, WifiLock, сохранением очереди и проверкой отключения оптимизации батареи.
                    </p>
                  </div>
                  <div className="p-4 rounded-lg bg-slate-50 border border-slate-200 space-y-1.5">
                    <div className="text-sm font-semibold text-slate-900">Перехват ссылок и торренты</div>
                    <p className="text-xs text-slate-600 leading-relaxed">
                      Принимает «Поделиться» из любых приложений, ссылки http/https на видео, <span className="font-mono">magnet:</span> и файлы <span className="font-mono">.torrent</span> (только на Android). Показывает содержимое и настройки перед стартом.
                    </p>
                  </div>
                  <div className="p-4 rounded-lg bg-slate-50 border border-slate-200 space-y-1.5">
                    <div className="text-sm font-semibold text-slate-900">Проверка железа и самопроверка</div>
                    <p className="text-xs text-slate-600 leading-relaxed">
                      Оценивает ядра CPU, ABI, ОЗУ, свободное место, аппаратные кодеки MediaCodec, режим энергосбережения и сеть. Проверяет уведомления, батарею, хранилище, движок видео, торрент-модуль и Mihomo с инструкциями по исправлению.
                    </p>
                  </div>
                  <div className="p-4 rounded-lg bg-slate-50 border border-slate-200 space-y-1.5">
                    <div className="text-sm font-semibold text-slate-900">Авто-цикл Mihomo</div>
                    <p className="text-xs text-slate-600 leading-relaxed">
                      Mihomo запускается автоматически при старте очереди загрузок и выключается после завершения последнего файла. При включённой подписке cookies принудительно отключены.
                    </p>
                  </div>
                </div>
              </section>

              <section className="bg-white border border-slate-200 rounded-xl p-6 space-y-4">
                <h3 className="text-base font-semibold text-slate-900">Как получить APK с GitHub</h3>
                <div className="grid grid-cols-1 md:grid-cols-3 gap-6 text-sm">
                  <div className="space-y-1.5">
                    <div className="text-xs text-slate-400 font-mono">01</div>
                    <div className="font-semibold text-slate-900">Синхронизируйте с GitHub</div>
                    <p className="text-slate-600 leading-relaxed">
                      Нажмите кнопку GitHub в чате, чтобы отправить проект в ваш репозиторий вместе с папкой <span className="font-mono text-slate-800">android/</span> и workflow.
                    </p>
                  </div>
                  <div className="space-y-1.5">
                    <div className="text-xs text-slate-400 font-mono">02</div>
                    <div className="font-semibold text-slate-900">Дождитесь GitHub Actions</div>
                    <p className="text-slate-600 leading-relaxed">
                      Сборка <span className="font-mono text-slate-800">Build Android APK (Качаем)</span> стартует сама на каждом push в <span className="font-mono">main</span> (Java 17 + Gradle 8.9).
                    </p>
                  </div>
                  <div className="space-y-1.5">
                    <div className="text-xs text-slate-400 font-mono">03</div>
                    <div className="font-semibold text-slate-900">Скачайте APK</div>
                    <p className="text-slate-600 leading-relaxed">
                      Откройте раздел Releases (или прямую ссылку в Summary последнего запуска Actions) и скачайте готовый файл <span className="font-mono text-slate-800">kachaem-android-v1.9.apk</span>. Дальше приложение обновляется само поверх старой версии.
                    </p>
                  </div>
                </div>
              </section>
            </>
          )}

          {/* TAB: 10 ORIGINAL ICONS */}
          {tab === 'icons' && (
            <section className="space-y-6">
              <div className="bg-white border border-slate-200 rounded-xl p-6 flex flex-wrap items-center justify-between gap-4">
                <div className="flex items-center gap-4">
                  <AppIconPreview id={settings.AppIconId} size={60} className="rounded-2xl shadow-sm" />
                  <div className="space-y-1">
                    <div className="text-xs text-slate-500">Выбрана сейчас</div>
                    <h2 className="text-lg font-bold text-slate-900">
                      #{getAppIcon(settings.AppIconId).number} «{getAppIcon(settings.AppIconId).name}»
                    </h2>
                    <p className="text-xs text-slate-600">
                      Скачайте <span className="font-mono">kachaem_{settings.AppIconId}.ico</span> и положите как <span className="font-mono">tools\kachaem.ico</span> — Windows-приложение сразу подхватит её.
                    </p>
                  </div>
                </div>
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={async () => {
                      await downloadIconAsIco(getAppIcon(settings.AppIconId).id as AppIconId);
                      showToast(`Скачана иконка kachaem_${settings.AppIconId}.ico`);
                    }}
                    className="inline-flex items-center gap-1.5 px-4 py-2 rounded-lg text-xs font-semibold text-white bg-blue-600 hover:bg-blue-700 cursor-pointer"
                  >
                    <Download className="w-3.5 h-3.5" />
                    Скачать .ICO
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      downloadIconAsSvg(getAppIcon(settings.AppIconId).id as AppIconId);
                      showToast(`Скачана SVG: kachaem_${settings.AppIconId}.svg`);
                    }}
                    className="inline-flex items-center gap-1.5 px-4 py-2 rounded-lg text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 cursor-pointer"
                  >
                    <Download className="w-3.5 h-3.5" />
                    Скачать .SVG
                  </button>
                </div>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-4">
                {APP_ICONS.map((icon) => {
                  const selected = settings.AppIconId === icon.id;
                  return (
                    <div
                      key={icon.id}
                      onClick={() => {
                        updateSettings({ AppIconId: icon.id });
                        showToast(`Выбрана иконка «${icon.name}»`);
                      }}
                      className={`bg-white rounded-xl border p-4 flex flex-col items-center text-center gap-3 cursor-pointer transition-all ${
                        selected
                          ? 'border-blue-600 ring-2 ring-blue-600/20'
                          : 'border-slate-200 hover:border-slate-300'
                      }`}
                    >
                      <AppIconPreview id={icon.id} size={72} className="rounded-2xl" />
                      <div className="space-y-0.5 min-w-0">
                        <div className="text-sm font-semibold text-slate-900">
                          {icon.number}. {icon.name}
                        </div>
                        <div className="text-[11px] text-slate-500">{icon.subtitle}</div>
                      </div>
                      <div className="flex items-center gap-1.5 w-full pt-1 mt-auto">
                        <button
                          type="button"
                          onClick={async (e) => {
                            e.stopPropagation();
                            await downloadIconAsIco(icon.id);
                            showToast(`Скачан файл kachaem_${icon.id}.ico`);
                          }}
                          className="flex-1 px-2 py-1.5 rounded-md text-[11px] font-medium bg-slate-100 hover:bg-slate-200 text-slate-800 cursor-pointer"
                        >
                          .ICO
                        </button>
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            downloadIconAsSvg(icon.id);
                            showToast(`Скачан файл kachaem_${icon.id}.svg`);
                          }}
                          className="flex-1 px-2 py-1.5 rounded-md text-[11px] font-medium bg-white border border-slate-200 hover:bg-slate-50 text-slate-700 cursor-pointer"
                        >
                          .SVG
                        </button>
                      </div>
                    </div>
                  );
                })}
              </div>
            </section>
          )}

          {/* TAB 2: PROFILES STUDIO */}
          {tab === 'profiles' && (
            <>
              <section className="grid grid-cols-1 xl:grid-cols-12 gap-6 items-start">
                <div className="xl:col-span-7 bg-white border border-slate-200 rounded-xl overflow-hidden">
                  <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between">
                    <h2 className="text-sm font-semibold text-slate-900">Все профили ({profiles.length})</h2>
                    <span className="text-xs text-slate-500 tabular-nums">Сохраняются локально</span>
                  </div>
                  <div className="divide-y divide-slate-100">
                    {profiles.map((p) => {
                      const isActive = p.Id === settings.ActiveProfile;
                      const isSelected = p.Id === editingProfile.Id;
                      return (
                        <div
                          key={p.Id}
                          onClick={() => setEditingId(p.Id)}
                          className={`px-5 py-4 flex items-center justify-between gap-4 cursor-pointer transition-colors ${
                            isSelected ? 'bg-blue-50/70' : 'hover:bg-slate-50'
                          }`}
                        >
                          <div className="min-w-0 space-y-1">
                            <div className="flex items-center gap-2">
                              <span className="text-sm font-semibold text-slate-900 truncate">{p.Name}</span>
                              {isActive && <span className="text-xs font-medium text-emerald-700 whitespace-nowrap">активен</span>}
                            </div>
                            <div className="text-xs text-slate-500 tabular-nums">
                              <span>{p.AudioOnly ? (p.AudioFormat || 'mp3').toUpperCase() : p.TargetHeight > 0 ? `${p.TargetHeight}p` : 'МАКС'}</span>
                              {!p.AudioOnly && (
                                <>
                                  <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                                  <span>{p.MaxFps > 0 ? `${p.MaxFps} fps` : 'любой FPS'}</span>
                                  <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                                  <span>{p.OutputContainer.toUpperCase()}</span>
                                </>
                              )}
                              <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                              <span>{getPolicyLabel(p.ConvertPolicy, p.AudioOnly)}</span>
                              {!p.AudioOnly && (
                                <>
                                  <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                                  <span>{getAudioCodecLabel(p.AudioCodec, p.AudioBitrate)}</span>
                                </>
                              )}
                              {p.MaxFileGB > 0 && (
                                <>
                                  <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                                  <span>≤ {p.MaxFileGB} ГБ</span>
                                </>
                              )}
                            </div>
                          </div>

                          <div className="flex items-center gap-2 shrink-0">
                            {!isActive && (
                              <button
                                type="button"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  updateSettings({ ActiveProfile: p.Id });
                                  setBProfileId(p.Id);
                                  showToast(`Активен: ${p.Name}`);
                                }}
                                className="px-3 py-1.5 rounded-md text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 whitespace-nowrap cursor-pointer"
                              >
                                Выбрать
                              </button>
                            )}
                            {!p.BuiltIn && (
                              <button
                                type="button"
                                aria-label={`Удалить профиль ${p.Name}`}
                                onClick={(e) => {
                                  e.stopPropagation();
                                  deleteCustomProfile(p.Id);
                                }}
                                className="p-1.5 rounded-md text-slate-400 hover:text-red-600 hover:bg-slate-100 cursor-pointer"
                              >
                                <Trash2 className="w-4 h-4" />
                              </button>
                            )}
                          </div>
                        </div>
                      );
                    })}
                  </div>
                </div>

                {/* Selected profile editor */}
                <div className="xl:col-span-5 bg-white border border-slate-200 rounded-xl p-6 space-y-5">
                  <div>
                    <div className="text-xs text-slate-500">
                      <span>{editingProfile.BuiltIn ? 'Встроенный профиль' : 'Пользовательский профиль'}</span>
                    </div>
                    <h3 className="text-base font-semibold text-slate-900 mt-1">{editingProfile.Name}</h3>
                    <p className="text-xs text-slate-600 mt-1 leading-relaxed">{editingProfile.Notes}</p>
                  </div>

                  {!editingProfile.AudioOnly ? (
                    <div className="grid grid-cols-2 gap-4">
                      <div>
                        <label className="block text-xs text-slate-500 mb-1.5">Политика конвертации</label>
                        <select
                          value={editingProfile.ConvertPolicy}
                          onChange={(e) => updateProfileField(editingProfile, { ConvertPolicy: e.target.value as ConvertPolicy })}
                          className={inputCls}
                        >
                          <option value="never">Без конвертации</option>
                          <option value="if_needed">По условию</option>
                          <option value="always">Всегда</option>
                        </select>
                      </div>
                      <div>
                        <label className="block text-xs text-slate-500 mb-1.5">Контейнер</label>
                        <select
                          value={editingProfile.OutputContainer}
                          onChange={(e) => updateProfileField(editingProfile, { OutputContainer: e.target.value as ContainerType })}
                          className={inputCls}
                        >
                          <option value="mkv">MKV</option>
                          <option value="mp4">MP4</option>
                        </select>
                      </div>
                      <div>
                        <label className="block text-xs text-slate-500 mb-1.5">Макс. высота</label>
                        <select
                          value={editingProfile.TargetHeight}
                          onChange={(e) => updateProfileField(editingProfile, { TargetHeight: Number(e.target.value) })}
                          className={inputCls}
                        >
                          <option value={0}>МАКС</option>
                          <option value={2160}>2160p (4K)</option>
                          <option value={1080}>1080p</option>
                          <option value={720}>720p</option>
                          <option value={480}>480p</option>
                        </select>
                      </div>
                      <div>
                        <label className="block text-xs text-slate-500 mb-1.5">Лимит размера (ГБ)</label>
                        <input
                          type="number"
                          min={0}
                          step={0.1}
                          value={editingProfile.MaxFileGB}
                          onChange={(e) => updateProfileField(editingProfile, { MaxFileGB: Math.max(0, Number(e.target.value) || 0) })}
                          className={`${inputCls} tabular-nums`}
                        />
                      </div>
                      <div>
                        <label className="block text-xs text-slate-500 mb-1.5">Аудиокодек</label>
                        <select
                          value={editingProfile.AudioCodec || 'auto'}
                          onChange={(e) => {
                            const nextCodec = e.target.value as AudioCodec;
                            const opts = getAudioBitrateOptions(nextCodec).map((o) => o.value);
                            const nextBr = opts.includes(editingProfile.AudioBitrate || 0) ? (editingProfile.AudioBitrate || 0) : 0;
                            updateProfileField(editingProfile, { AudioCodec: nextCodec, AudioBitrate: nextBr });
                          }}
                          className={inputCls}
                        >
                          {AUDIO_CODEC_OPTIONS.map((o) => (
                            <option key={o.value} value={o.value}>
                              {o.label}
                            </option>
                          ))}
                        </select>
                      </div>
                      <div>
                        <label className="block text-xs text-slate-500 mb-1.5">Битрейт аудио</label>
                        <select
                          value={editingProfile.AudioBitrate || 0}
                          disabled={(editingProfile.AudioCodec || 'auto') === 'auto'}
                          onChange={(e) => updateProfileField(editingProfile, { AudioBitrate: Number(e.target.value) })}
                          className={inputCls}
                        >
                          {getAudioBitrateOptions(editingProfile.AudioCodec || 'auto').map((o) => (
                            <option key={o.value} value={o.value}>
                              {o.label}
                            </option>
                          ))}
                        </select>
                      </div>
                    </div>
                  ) : (
                    <div>
                      <label className="block text-xs text-slate-500 mb-1.5">Формат аудио</label>
                      <select
                        value={editingProfile.AudioFormat || 'mp3'}
                        onChange={(e) =>
                          updateProfileField(editingProfile, {
                            AudioFormat: e.target.value as 'mp3' | 'm4a' | 'opus',
                            OutputContainer: e.target.value === 'm4a' ? 'm4a' : 'mp3',
                          })
                        }
                        className={inputCls}
                      >
                        <option value="mp3">MP3</option>
                        <option value="m4a">M4A (AAC)</option>
                        <option value="opus">Opus</option>
                      </select>
                    </div>
                  )}

                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Доп. флаги yt-dlp для этого профиля</label>
                    <input
                      type="text"
                      value={editingProfile.CustomArgs || ''}
                      onChange={(e) => updateProfileField(editingProfile, { CustomArgs: e.target.value })}
                      placeholder="--sleep-interval 2 --limit-rate 8M"
                      className={`${inputCls} font-mono text-xs`}
                    />
                  </div>
                </div>
              </section>

              {/* Create custom profile */}
              <section className="bg-white border border-slate-200 rounded-xl p-6 space-y-5">
                <div className="flex items-center gap-2">
                  <SlidersHorizontal className="w-4 h-4 text-slate-500" />
                  <h3 className="text-sm font-semibold text-slate-900">Создать свой профиль</h3>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Название</label>
                    <input
                      type="text"
                      value={newName}
                      onChange={(e) => setNewName(e.target.value)}
                      placeholder="Например: ТВ на кухне"
                      className={inputCls}
                    />
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Формат</label>
                    <select value={newCont} onChange={(e) => setNewCont(e.target.value as ContainerType)} className={inputCls}>
                      <option value="mkv">MKV</option>
                      <option value="mp4">MP4</option>
                      <option value="mp3">MP3 (только аудио)</option>
                      <option value="m4a">M4A (только аудио)</option>
                    </select>
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Конвертация</label>
                    <select
                      value={newPolicy}
                      disabled={newCont === 'mp3' || newCont === 'm4a'}
                      onChange={(e) => setNewPolicy(e.target.value as ConvertPolicy)}
                      className={inputCls}
                    >
                      <option value="never">Без конвертации</option>
                      <option value="if_needed">По условию</option>
                      <option value="always">Всегда</option>
                    </select>
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Макс. высота</label>
                    <select
                      value={newHeight}
                      disabled={newCont === 'mp3' || newCont === 'm4a'}
                      onChange={(e) => setNewHeight(Number(e.target.value))}
                      className={inputCls}
                    >
                      <option value={0}>МАКС</option>
                      <option value={2160}>2160p (4K)</option>
                      <option value={1080}>1080p</option>
                      <option value={720}>720p</option>
                      <option value={480}>480p</option>
                    </select>
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Макс. FPS</label>
                    <select
                      value={newFps}
                      disabled={newCont === 'mp3' || newCont === 'm4a'}
                      onChange={(e) => setNewFps(Number(e.target.value))}
                      className={inputCls}
                    >
                      <option value={0}>Любой</option>
                      <option value={30}>30 fps</option>
                      <option value={60}>60 fps</option>
                    </select>
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Лимит ГБ (0 = выкл)</label>
                    <input
                      type="number"
                      min={0}
                      step={0.1}
                      value={newLimit}
                      onChange={(e) => setNewLimit(Math.max(0, Number(e.target.value) || 0))}
                      className={`${inputCls} tabular-nums`}
                    />
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Аудиокодек</label>
                    <select
                      value={newAudioCodec}
                      disabled={newCont === 'mp3' || newCont === 'm4a'}
                      onChange={(e) => {
                        const c = e.target.value as AudioCodec;
                        setNewAudioCodec(c);
                        setNewAudioBitrate(0);
                      }}
                      className={inputCls}
                    >
                      {AUDIO_CODEC_OPTIONS.map((o) => (
                        <option key={o.value} value={o.value}>
                          {o.label}
                        </option>
                      ))}
                    </select>
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Битрейт аудио</label>
                    <select
                      value={newAudioBitrate}
                      disabled={newCont === 'mp3' || newCont === 'm4a' || newAudioCodec === 'auto'}
                      onChange={(e) => setNewAudioBitrate(Number(e.target.value))}
                      className={inputCls}
                    >
                      {getAudioBitrateOptions(newAudioCodec).map((o) => (
                        <option key={o.value} value={o.value}>
                          {o.label}
                        </option>
                      ))}
                    </select>
                  </div>
                </div>
                <div className="flex flex-col sm:flex-row gap-3 items-stretch sm:items-end">
                  <div className="flex-1">
                    <label className="block text-xs text-slate-500 mb-1.5">Шаблон доп. флагов yt-dlp</label>
                    <input
                      type="text"
                      value={newArgs}
                      onChange={(e) => setNewArgs(e.target.value)}
                      placeholder="--sub-langs ru,en"
                      className={`${inputCls} font-mono text-xs`}
                    />
                  </div>
                  <button
                    type="button"
                    onClick={createCustomProfile}
                    className="inline-flex items-center justify-center gap-2 px-4 py-2 rounded-lg text-sm font-semibold text-white bg-blue-600 hover:bg-blue-700 transition-colors whitespace-nowrap cursor-pointer"
                  >
                    <Plus className="w-4 h-4" />
                    Добавить профиль
                  </button>
                </div>
              </section>
            </>
          )}

          {/* TAB 3: CLI COMMAND BUILDER */}
          {tab === 'builder' && (
            <section className="space-y-6">
              <div className="bg-white border border-slate-200 rounded-xl p-6 space-y-5">
                <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
                  <div className="lg:col-span-8">
                    <label className="block text-xs text-slate-500 mb-1.5">Ссылка на видео или плейлист</label>
                    <input
                      type="text"
                      value={bUrl}
                      onChange={(e) => setBUrl(e.target.value)}
                      placeholder="https://www.youtube.com/watch?v=..."
                      className={inputCls}
                    />
                  </div>
                  <div className="lg:col-span-4">
                    <label className="block text-xs text-slate-500 mb-1.5">Профиль</label>
                    <select value={builderProfile.Id} onChange={(e) => setBProfileId(e.target.value)} className={inputCls}>
                      {profiles.map((p) => (
                        <option key={p.Id} value={p.Id}>
                          {p.Name}
                        </option>
                      ))}
                    </select>
                  </div>
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Вырезать отрезок (опционально)</label>
                    <input
                      type="text"
                      value={bSection}
                      onChange={(e) => setBSection(e.target.value)}
                      placeholder="00:01:00-00:05:30"
                      className={`${inputCls} font-mono`}
                    />
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">SponsorBlock</label>
                    <select value={bSponsor} onChange={(e) => setBSponsor(e.target.value as SponsorBlockMode)} className={inputCls}>
                      <option value="off">Выключено</option>
                      <option value="remove">Вырезать рекламу/интро</option>
                      <option value="mark">Отметить главами</option>
                    </select>
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Доп. флаги</label>
                    <input
                      type="text"
                      value={bExtra}
                      onChange={(e) => setBExtra(e.target.value)}
                      placeholder="--limit-rate 5M"
                      className={`${inputCls} font-mono text-xs`}
                    />
                  </div>
                </div>

                <div className="flex flex-wrap gap-x-6 gap-y-3 text-sm text-slate-700">
                  <label className="inline-flex items-center gap-2 cursor-pointer">
                    <input type="checkbox" checked={bPlaylist} onChange={(e) => setBPlaylist(e.target.checked)} className="accent-blue-600 w-4 h-4" />
                    Весь плейлист
                  </label>
                  <label className="inline-flex items-center gap-2 cursor-pointer">
                    <input type="checkbox" checked={bArchive} onChange={(e) => setBArchive(e.target.checked)} className="accent-blue-600 w-4 h-4" />
                    Архив скачанных
                  </label>
                  <label className="inline-flex items-center gap-2 cursor-pointer">
                    <input type="checkbox" checked={bChapters} onChange={(e) => setBChapters(e.target.checked)} className="accent-blue-600 w-4 h-4" />
                    Разбить по главам
                  </label>
                  <label className="inline-flex items-center gap-2 cursor-pointer">
                    <input type="checkbox" checked={bSubs} onChange={(e) => setBSubs(e.target.checked)} className="accent-blue-600 w-4 h-4" />
                    Вшить субтитры
                  </label>
                  <label className="inline-flex items-center gap-2 cursor-pointer">
                    <input type="checkbox" checked={bThumb} onChange={(e) => setBThumb(e.target.checked)} className="accent-blue-600 w-4 h-4" />
                    Вшить обложку
                  </label>
                  <label className="inline-flex items-center gap-2 cursor-pointer">
                    <input type="checkbox" checked={bMeta} onChange={(e) => setBMeta(e.target.checked)} className="accent-blue-600 w-4 h-4" />
                    Метаданные
                  </label>
                </div>
              </div>

              <div className="bg-white border border-slate-200 rounded-xl overflow-hidden">
                <div className="px-5 py-3.5 border-b border-slate-200 flex items-center justify-between gap-4">
                  <div className="text-xs text-slate-500">
                    <span>Готовая команда yt-dlp</span>
                    <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                    <span>{builderProfile.Name}</span>
                  </div>
                  <button
                    type="button"
                    onClick={() => copyText(generatedCmd, 'cmd')}
                    className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-md text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 transition-colors cursor-pointer"
                  >
                    {copiedKey === 'cmd' ? <Check className="w-3.5 h-3.5 text-emerald-600" /> : <Copy className="w-3.5 h-3.5" />}
                    {copiedKey === 'cmd' ? 'Скопировано' : 'Копировать'}
                  </button>
                </div>
                <pre className="p-5 text-xs font-mono text-slate-800 overflow-x-auto leading-relaxed bg-slate-50">
                  {generatedCmd}
                </pre>
              </div>
            </section>
          )}

          {/* TAB 4: SETTINGS & PS50C490 */}
          {tab === 'settings' && (
            <section className="space-y-6">
              <div className="bg-white border border-slate-200 rounded-xl p-6 space-y-5">
                <div className="flex flex-wrap items-center justify-between gap-3">
                  <h2 className="text-sm font-semibold text-slate-900">Параметры приложения (youtube_tv_settings.json)</h2>
                  <div className="flex items-center gap-2">
                    <input
                      ref={fileInputRef}
                      type="file"
                      accept=".json,application/json"
                      className="hidden"
                      onChange={(e) => {
                        const f = e.target.files?.[0];
                        if (f) importSettingsJson(f);
                        e.target.value = '';
                      }}
                    />
                    <button
                      type="button"
                      onClick={() => fileInputRef.current?.click()}
                      className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-md text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 cursor-pointer"
                    >
                      <Upload className="w-3.5 h-3.5" />
                      Импорт JSON
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        setSettings(DEFAULT_SETTINGS);
                        showToast('Настройки сброшены');
                      }}
                      className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-md text-xs font-medium text-slate-600 bg-white border border-slate-200 hover:border-slate-300 cursor-pointer"
                    >
                      <RotateCcw className="w-3.5 h-3.5" />
                      Сброс
                    </button>
                  </div>
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Папка сохранения (Windows)</label>
                    <div className="relative">
                      <input
                        type="text"
                        value={settings.OutDir}
                        onChange={(e) => updateSettings({ OutDir: e.target.value })}
                        className={`${inputCls} pr-9 font-mono text-xs`}
                      />
                      <FolderOpen className="w-4 h-4 text-slate-400 absolute right-3 top-2.5 pointer-events-none" />
                    </div>
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Файл архива (--download-archive)</label>
                    <input
                      type="text"
                      value={settings.ArchiveFile}
                      onChange={(e) => updateSettings({ ArchiveFile: e.target.value })}
                      className={`${inputCls} font-mono text-xs`}
                    />
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Фрагменты (-N)</label>
                    <input
                      type="number"
                      min={1}
                      max={16}
                      value={settings.Fragments}
                      onChange={(e) => updateSettings({ Fragments: Math.min(16, Math.max(1, Number(e.target.value) || 4)) })}
                      className={`${inputCls} tabular-nums`}
                    />
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Одновременных загрузок (0 = все)</label>
                    <input
                      type="number"
                      min={0}
                      max={10}
                      value={settings.MaxParallel}
                      onChange={(e) => updateSettings({ MaxParallel: Math.min(10, Math.max(0, Number(e.target.value) || 0)) })}
                      className={`${inputCls} tabular-nums`}
                    />
                  </div>
                </div>

                {/* Link Action & File Naming */}
                <div className="pt-4 border-t border-slate-200 space-y-4">
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                    <div>
                      <label className="block text-xs text-slate-500 mb-1.5">Поведение при добавлении ссылки</label>
                      <select
                        value={settings.LinkActionMode}
                        onChange={(e) => updateSettings({ LinkActionMode: e.target.value as AppSettings['LinkActionMode'] })}
                        className={inputCls}
                      >
                        <option value="auto">Сразу качать по активному профилю</option>
                        <option value="prompt">Меню выбора потока и профиля</option>
                      </select>
                      <p className="text-[11px] text-slate-500 mt-1">
                        {settings.LinkActionMode === 'auto'
                          ? 'Без лишних подтверждений: ссылка сразу идёт в загрузку с настройками активного профиля.'
                          : 'Сначала показывает потоки видео (с вопросом о конвертации) и кнопки быстрого запуска по профилю.'}
                      </p>
                    </div>
                    <div className="flex items-start pt-5">
                      <label className="inline-flex items-center gap-2 text-sm text-slate-800 cursor-pointer">
                        <input
                          type="checkbox"
                          checked={settings.CleanTitle}
                          onChange={(e) => updateSettings({ CleanTitle: e.target.checked })}
                          className="accent-blue-600 w-4 h-4"
                        />
                        Очищать название от хэштегов и мусора
                      </label>
                    </div>
                  </div>

                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                    <div className="space-y-2">
                      <label className="block text-xs text-slate-500">Шаблон подпапки (пусто = без подпапки)</label>
                      <input
                        type="text"
                        value={settings.SubfolderTemplate}
                        onChange={(e) => updateSettings({ SubfolderTemplate: e.target.value })}
                        placeholder="{channel}"
                        className={`${inputCls} font-mono text-xs`}
                      />
                      <div className="flex flex-wrap gap-1.5">
                        {[
                          ['', 'Без подпапки'],
                          ['{channel}', 'Канал'],
                          ['{uploader}', 'Автор'],
                          ['{channel}/{year}', 'Канал/Год'],
                          ['{playlist}', 'Плейлист'],
                          ['{date}', 'Дата'],
                        ].map(([tpl, label]) => (
                          <button
                            key={label}
                            type="button"
                            onClick={() => updateSettings({ SubfolderTemplate: tpl })}
                            className={`px-2 py-1 rounded text-[11px] font-medium cursor-pointer border ${
                              settings.SubfolderTemplate === tpl
                                ? 'bg-blue-600 text-white border-blue-600'
                                : 'bg-slate-50 text-slate-700 border-slate-200 hover:bg-slate-100'
                            }`}
                          >
                            {label}
                          </button>
                        ))}
                      </div>
                    </div>

                    <div className="space-y-2">
                      <label className="block text-xs text-slate-500">Шаблон имени файла</label>
                      <input
                        type="text"
                        value={settings.FilenameTemplate}
                        onChange={(e) => updateSettings({ FilenameTemplate: e.target.value })}
                        placeholder="{date} - {title}"
                        className={`${inputCls} font-mono text-xs`}
                      />
                      <div className="flex flex-wrap gap-1.5">
                        {[
                          ['{date}', '+Дата'],
                          ['{title}', '+Название'],
                          ['{channel}', '+Канал'],
                          ['{uploader}', '+Автор'],
                          ['{year}', '+Год'],
                          ['{res}', '+Качество'],
                          ['{id}', '+ID'],
                        ].map(([tok, label]) => (
                          <button
                            key={tok}
                            type="button"
                            onClick={() =>
                              updateSettings({
                                FilenameTemplate: settings.FilenameTemplate.trim()
                                  ? `${settings.FilenameTemplate.trim()} - ${tok}`
                                  : tok,
                              })
                            }
                            className="px-2 py-1 rounded text-[11px] font-medium bg-blue-50 text-blue-700 border border-blue-200 hover:bg-blue-100 cursor-pointer"
                          >
                            {label}
                          </button>
                        ))}
                      </div>
                    </div>
                  </div>

                  <div className="p-3.5 rounded-lg bg-slate-50 border border-slate-200 space-y-2">
                    <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                      <div>
                        <label className="block text-[11px] text-slate-500 mb-1">Проверка очистки названия</label>
                        <input
                          type="text"
                          value={sampleDirtyTitle}
                          onChange={(e) => setSampleDirtyTitle(e.target.value)}
                          className={`${inputCls} text-xs`}
                        />
                      </div>
                      <div className="space-y-1">
                        <div className="text-[11px] text-slate-500">Итоговый путь (YouTube / Rutube)</div>
                        <div className="px-3 py-2 rounded-lg bg-white border border-slate-200 font-mono text-xs text-slate-800 break-all">
                          {buildOutputPathPreview(settings, sampleDirtyTitle)}
                        </div>
                        {settings.CleanTitle && (
                          <div className="text-[11px] text-emerald-700">
                            Заголовок: {cleanVideoTitle(sampleDirtyTitle, false)}
                          </div>
                        )}
                      </div>
                    </div>
                  </div>
                </div>

                <div className="pt-4 border-t border-slate-200 space-y-4">
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                    <div>
                      <label className="block text-xs text-slate-500 mb-1.5">Режим прокси</label>
                      <select
                        value={settings.ProxyMode}
                        onChange={(e) => updateSettings({ ProxyMode: e.target.value as AppSettings['ProxyMode'] })}
                        className={inputCls}
                      >
                        <option value="">Без прокси</option>
                        <option value="local">Локальный прокси (HTTP/SOCKS)</option>
                        <option value="mihomo_sub">Подписка Mihomo (автопоиск серверов)</option>
                      </select>
                    </div>
                    <div>
                      <label className="block text-xs text-slate-500 mb-1.5">Адрес локального прокси</label>
                      <input
                        type="text"
                        value={settings.ProxyUrl}
                        disabled={settings.ProxyMode !== 'local'}
                        onChange={(e) => updateSettings({ ProxyUrl: e.target.value })}
                        placeholder="http://127.0.0.1:7890"
                        className={`${inputCls} font-mono text-xs`}
                      />
                    </div>
                  </div>

                  {settings.ProxyMode === 'mihomo_sub' && (
                    <div className="p-4 rounded-lg bg-slate-50 border border-slate-200 space-y-4">
                      <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
                        <div className="lg:col-span-8">
                          <label className="block text-xs text-slate-500 mb-1.5">Ссылка на подписку Mihomo / Clash (URL или путь к .yaml)</label>
                          <input
                            type="text"
                            value={settings.SubUrl}
                            onChange={(e) => updateSettings({ SubUrl: e.target.value })}
                            placeholder="https://example.com/sub/clash.yaml"
                            className={`${inputCls} font-mono text-xs`}
                          />
                        </div>
                        <div className="lg:col-span-4">
                          <label className="block text-xs text-slate-500 mb-1.5">Шаг переключения (МБ/с)</label>
                          <input
                            type="number"
                            min={0.5}
                            max={100}
                            step={0.5}
                            value={settings.ProxySwitchStep}
                            onChange={(e) => updateSettings({ ProxySwitchStep: Math.max(0.5, Number(e.target.value) || 3) })}
                            className={`${inputCls} tabular-nums`}
                          />
                        </div>
                      </div>
                      <label className="inline-flex items-center gap-2 text-sm text-slate-800 cursor-pointer">
                        <input
                          type="checkbox"
                          checked={settings.BgProxySearch}
                          onChange={(e) => updateSettings({ BgProxySearch: e.target.checked })}
                          className="accent-blue-600 w-4 h-4"
                        />
                        Фоновый поиск самого быстрого сервера по кругу (переключает, если сервер быстрее на +{settings.ProxySwitchStep} МБ/с)
                      </label>
                      <label className="inline-flex items-center gap-2 text-sm text-slate-800 cursor-pointer">
                        <input
                          type="checkbox"
                          checked={settings.AutoMihomoLifecycle}
                          onChange={(e) => updateSettings({ AutoMihomoLifecycle: e.target.checked })}
                          className="accent-blue-600 w-4 h-4"
                        />
                        Автоматически запускать Mihomo вместе со скачиванием и выключать после окончания
                      </label>
                      <label className="inline-flex items-start gap-2 text-sm text-slate-800 cursor-pointer">
                        <input
                          type="checkbox"
                          checked={settings.SkipMihomoOnVpn}
                          onChange={(e) => updateSettings({ SkipMihomoOnVpn: e.target.checked })}
                          className="accent-blue-600 w-4 h-4 mt-0.5"
                        />
                        <span>
                          При активном VPN не запускать Mihomo
                          <span className="block text-xs text-slate-500">
                            Выключите, только если приложение добавлено в исключения VPN (Split Tunneling)
                          </span>
                        </span>
                      </label>
                      <p className="text-xs text-amber-700 font-medium">
                        В режиме подписки Mihomo cookies принудительно отключены ради безопасности аккаунта.
                      </p>
                    </div>
                  )}

                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                    <div>
                      <label className="block text-xs text-slate-500 mb-1.5">Cookies</label>
                      <select
                        value={settings.CookieMode}
                        disabled={settings.ProxyMode === 'mihomo_sub'}
                        onChange={(e) => updateSettings({ CookieMode: e.target.value as AppSettings['CookieMode'] })}
                        className={inputCls}
                      >
                        <option value="none">Без cookies</option>
                        <option value="file">cookies.txt</option>
                        <option value="browser">Из браузера</option>
                      </select>
                    </div>
                    <div>
                      <label className="block text-xs text-slate-500 mb-1.5">Языки субтитров</label>
                      <input
                        type="text"
                        value={settings.SubLangs}
                        onChange={(e) => updateSettings({ SubLangs: e.target.value })}
                        placeholder="ru,en"
                        className={`${inputCls} font-mono text-xs`}
                      />
                    </div>
                  </div>
                </div>

                <div className="pt-4 border-t border-slate-200 space-y-4">
                  <div className="flex flex-wrap gap-x-6 gap-y-3 text-sm text-slate-700">
                    <label className="inline-flex items-center gap-2 cursor-pointer font-medium text-slate-900">
                      <input type="checkbox" checked={settings.AutoUpdateTools} onChange={(e) => updateSettings({ AutoUpdateTools: e.target.checked })} className="accent-blue-600 w-4 h-4" />
                      Автообновление yt-dlp, ffmpeg и deno
                    </label>
                    <label className="inline-flex items-center gap-2 cursor-pointer">
                      <input type="checkbox" checked={settings.UseArchive} onChange={(e) => updateSettings({ UseArchive: e.target.checked })} className="accent-blue-600 w-4 h-4" />
                      Архив плейлистов
                    </label>
                    <label className="inline-flex items-center gap-2 cursor-pointer">
                      <input type="checkbox" checked={settings.EmbedSubs} onChange={(e) => updateSettings({ EmbedSubs: e.target.checked })} className="accent-blue-600 w-4 h-4" />
                      Вшивать субтитры
                    </label>
                    <label className="inline-flex items-center gap-2 cursor-pointer">
                      <input type="checkbox" checked={settings.EmbedThumbnail} onChange={(e) => updateSettings({ EmbedThumbnail: e.target.checked })} className="accent-blue-600 w-4 h-4" />
                      Вшивать обложку
                    </label>
                    <label className="inline-flex items-center gap-2 cursor-pointer">
                      <input type="checkbox" checked={settings.EmbedMetadata} onChange={(e) => updateSettings({ EmbedMetadata: e.target.checked })} className="accent-blue-600 w-4 h-4" />
                      Вшивать метаданные
                    </label>
                  </div>
                  <div>
                    <label className="block text-xs text-slate-500 mb-1.5">Глобальные доп. флаги yt-dlp</label>
                    <input
                      type="text"
                      value={settings.CustomArgs}
                      onChange={(e) => updateSettings({ CustomArgs: e.target.value })}
                      placeholder="--retries 10"
                      className={`${inputCls} font-mono text-xs`}
                    />
                  </div>
                </div>
              </div>

              {/* Confirmed PS50C490 findings */}
              <div className="bg-white border border-slate-200 rounded-xl p-6 space-y-4">
                <div>
                  <div className="text-xs text-slate-500">
                    <span>Samsung PS50C490</span>
                    <span aria-hidden="true" className="mx-1.5 text-slate-300">·</span>
                    <span className="font-mono">T-VAL4DEUC-1002.0</span>
                  </div>
                  <h3 className="text-base font-semibold text-slate-900 mt-1">Проверенные параметры совместимости</h3>
                </div>

                <div className="overflow-x-auto">
                  <table className="w-full text-sm border-collapse">
                    <thead>
                      <tr className="text-left text-xs text-slate-500 border-b border-slate-200">
                        <th className="py-2 pr-4 font-medium">Параметр</th>
                        <th className="py-2 pr-4 font-medium">Проверенное значение</th>
                        <th className="py-2 font-medium">Причина</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100 text-slate-700 tabular-nums">
                      <tr>
                        <td className="py-2.5 pr-4 text-slate-900 font-medium">Контейнер для длинных видео</td>
                        <td className="py-2.5 pr-4 font-mono text-emerald-700">MKV (по умолчанию)</td>
                        <td className="py-2.5 text-slate-600">Подтверждено на файле 3ч18м со звуком</td>
                      </tr>
                      <tr>
                        <td className="py-2.5 pr-4 text-slate-900 font-medium">Исправление MP4 (FFmpeg 9.0)</td>
                        <td className="py-2.5 pr-4 font-mono">-movie_timescale 1000</td>
                        <td className="py-2.5 text-slate-600">Не даёт перейти на 64-bit mvhd v1 после 190.2 с</td>
                      </tr>
                      <tr>
                        <td className="py-2.5 pr-4 text-slate-900 font-medium">Видео / частота кадров</td>
                        <td className="py-2.5 pr-4 font-mono">H.264 High@L4.0 · 1080p 30fps</td>
                        <td className="py-2.5 text-slate-600">1080p60 (L4.2) не поддерживается чипсетом C-серии</td>
                      </tr>
                      <tr>
                        <td className="py-2.5 pr-4 text-slate-900 font-medium">Лимит размера</td>
                        <td className="py-2.5 pr-4 font-mono">≤ 3.9 ГБ</td>
                        <td className="py-2.5 text-slate-600">Безопасный запас под FAT32 и старый плеер ТВ</td>
                      </tr>
                    </tbody>
                  </table>
                </div>
              </div>
            </section>
          )}
        </main>
      </div>

      {notice && (
        <div
          role="status"
          className="fixed right-6 bottom-6 px-4 py-2.5 rounded-lg bg-slate-900 text-sm text-white shadow-lg z-50"
        >
          {notice}
        </div>
      )}
    </div>
  );
}

export default App;
