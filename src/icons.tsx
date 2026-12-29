import React from 'react';

export type AppIconId =
  | 'pulse_arrow'
  | 'orbit_drop'
  | 'prism_play'
  | 'turbo_bolt'
  | 'compass_k'
  | 'wave_stream'
  | 'ribbon_fold'
  | 'radar_sync'
  | 'magnet_tv'
  | 'crystal_stack';

export interface AppIconDef {
  id: AppIconId;
  number: number;
  name: string;
  subtitle: string;
  accent: string;
  isDefault?: boolean;
  svg: string;
}

export const APP_ICONS: AppIconDef[] = [
  {
    id: 'pulse_arrow',
    number: 1,
    name: 'Импульс',
    subtitle: 'Кобальт · стрелка загрузки',
    accent: '#2563EB',
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <defs>
    <linearGradient id="g1" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#3B82F6"/>
      <stop offset="100%" stop-color="#1D4ED8"/>
    </linearGradient>
  </defs>
  <rect width="128" height="128" rx="30" fill="url(#g1)"/>
  <path d="M64 26v44" stroke="#FFFFFF" stroke-width="12" stroke-linecap="round"/>
  <path d="M40 54l24 24 24-24" fill="none" stroke="#FFFFFF" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M32 96h64" stroke="#BFDBFE" stroke-width="10" stroke-linecap="round"/>
  <circle cx="96" cy="34" r="8" fill="#60A5FA"/>
</svg>`,
  },
  {
    id: 'orbit_drop',
    number: 2,
    name: 'Орбита',
    subtitle: 'Бирюза и индиго',
    accent: '#0891B2',
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <defs>
    <linearGradient id="g2" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#06B6D4"/>
      <stop offset="100%" stop-color="#3730A3"/>
    </linearGradient>
  </defs>
  <rect width="128" height="128" rx="30" fill="url(#g2)"/>
  <ellipse cx="64" cy="66" rx="40" ry="18" transform="rotate(-18 64 66)" fill="none" stroke="#A5F3FC" stroke-width="5.5" opacity="0.85"/>
  <path d="M64 26C64 26 42 54 42 70a22 22 0 0 0 44 0C86 54 64 26 64 26Z" fill="#FFFFFF"/>
  <path d="M64 56v22m0 0l-9-9m9 9l9-9" fill="none" stroke="#0E7490" stroke-width="6.5" stroke-linecap="round" stroke-linejoin="round"/>
</svg>`,
  },
  {
    id: 'prism_play',
    number: 3,
    name: 'Призма',
    subtitle: 'Геометрия · синий и мята',
    accent: '#0F766E',
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <rect width="128" height="128" rx="30" fill="#0F172A"/>
  <polygon points="34,26 98,64 34,102" fill="#14B8A6" opacity="0.28"/>
  <polygon points="38,32 90,64 38,96" fill="#2DD4BF"/>
  <polygon points="38,64 90,64 38,96" fill="#0EA5E9"/>
  <path d="M52 54v22m0 0l-8-8m8 8l8-8" fill="none" stroke="#FFFFFF" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>
</svg>`,
  },
  {
    id: 'turbo_bolt',
    number: 4,
    name: 'Турбо',
    subtitle: 'Янтарь · энергия и скорость',
    accent: '#EA580C',
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <defs>
    <linearGradient id="g4" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#F59E0B"/>
      <stop offset="100%" stop-color="#DC2626"/>
    </linearGradient>
  </defs>
  <rect width="128" height="128" rx="30" fill="url(#g4)"/>
  <path d="M72 20L38 68h24l-8 40 36-48H66l6-40Z" fill="#FFFFFF" stroke="#FFFFFF" stroke-width="2" stroke-linejoin="round"/>
</svg>`,
  },
  {
    id: 'compass_k',
    number: 5,
    name: 'Буква К',
    subtitle: 'Выбрана · монограмма «Качаем»',
    accent: '#1E293B',
    isDefault: true,
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <rect width="128" height="128" rx="30" fill="#1E293B"/>
  <rect x="30" y="28" width="16" height="72" rx="8" fill="#FFFFFF"/>
  <path d="M46 64l36-30" stroke="#60A5FA" stroke-width="15" stroke-linecap="round"/>
  <path d="M46 64l36 30" stroke="#FFFFFF" stroke-width="15" stroke-linecap="round"/>
  <circle cx="94" cy="92" r="8" fill="#3B82F6"/>
</svg>`,
  },
  {
    id: 'wave_stream',
    number: 6,
    name: 'Поток',
    subtitle: 'Изумруд · волны и загрузка',
    accent: '#059669',
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <defs>
    <linearGradient id="g6" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#10B981"/>
      <stop offset="100%" stop-color="#047857"/>
    </linearGradient>
  </defs>
  <rect width="128" height="128" rx="30" fill="url(#g6)"/>
  <path d="M32 36a42 42 0 0 1 64 0" fill="none" stroke="#A7F3D0" stroke-width="8" stroke-linecap="round"/>
  <path d="M44 52a26 26 0 0 1 40 0" fill="none" stroke="#D1FAE5" stroke-width="8" stroke-linecap="round"/>
  <path d="M64 56v34m0 0l-14-14m14 14l14-14" fill="none" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
  <rect x="30" y="98" width="68" height="8" rx="4" fill="#FFFFFF" opacity="0.9"/>
</svg>`,
  },
  {
    id: 'ribbon_fold',
    number: 7,
    name: 'Лента',
    subtitle: 'Оригами · фиолет и индиго',
    accent: '#7C3AED',
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <defs>
    <linearGradient id="g7" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#8B5CF6"/>
      <stop offset="100%" stop-color="#4338CA"/>
    </linearGradient>
  </defs>
  <rect width="128" height="128" rx="30" fill="url(#g7)"/>
  <path d="M28 40l36 32v28L28 68V40Z" fill="#DDD6FE"/>
  <path d="M100 40L64 72v28l36-32V40Z" fill="#FFFFFF"/>
  <path d="M44 26l20 18 20-18" fill="none" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" opacity="0.75"/>
</svg>`,
  },
  {
    id: 'radar_sync',
    number: 8,
    name: 'Радар',
    subtitle: 'Скан и автоподбор скорости',
    accent: '#0284C7',
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <rect width="128" height="128" rx="30" fill="#0C4A6E"/>
  <circle cx="64" cy="64" r="38" fill="none" stroke="#38BDF8" stroke-width="5" opacity="0.4"/>
  <circle cx="64" cy="64" r="24" fill="none" stroke="#7DD3FC" stroke-width="5" opacity="0.65"/>
  <path d="M46 52l18 18 18-18" fill="none" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M46 72l18 18 18-18" fill="none" stroke="#38BDF8" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
</svg>`,
  },
  {
    id: 'magnet_tv',
    number: 9,
    name: 'Экран ТВ',
    subtitle: 'Видео на большой экран',
    accent: '#2563EB',
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <rect width="128" height="128" rx="30" fill="#FFFFFF" stroke="#E2E8F0" stroke-width="2"/>
  <rect x="20" y="28" width="88" height="60" rx="14" fill="#2563EB"/>
  <polygon points="56,44 80,58 56,72" fill="#FFFFFF"/>
  <path d="M44 100h40" stroke="#0F172A" stroke-width="8" stroke-linecap="round"/>
  <path d="M64 88v12" stroke="#0F172A" stroke-width="8"/>
</svg>`,
  },
  {
    id: 'crystal_stack',
    number: 10,
    name: 'Пакет',
    subtitle: 'Коралл · многофайловая очередь',
    accent: '#E11D48',
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <defs>
    <linearGradient id="g10" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#FB7185"/>
      <stop offset="100%" stop-color="#9F1239"/>
    </linearGradient>
  </defs>
  <rect width="128" height="128" rx="30" fill="url(#g10)"/>
  <polygon points="64,22 100,42 64,62 28,42" fill="#FFFFFF"/>
  <path d="M28 60l36 20 36-20" fill="none" stroke="#FFE4E6" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M28 80l36 20 36-20" fill="none" stroke="#FFFFFF" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
</svg>`,
  },
];

export function getAppIcon(id?: string): AppIconDef {
  return APP_ICONS.find((i) => i.id === id) || APP_ICONS[0];
}

export const AppIconPreview: React.FC<{ id?: string; size?: number; className?: string }> = ({
  id,
  size = 48,
  className = '',
}) => {
  const icon = getAppIcon(id);
  const src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(icon.svg)}`;
  return (
    <img
      src={src}
      alt={`Иконка Качаем: ${icon.name}`}
      width={size}
      height={size}
      className={`select-none shrink-0 ${className}`}
      style={{ width: size, height: size }}
    />
  );
};

async function renderSvgToPngBytes(svg: string, size: number): Promise<Uint8Array> {
  return new Promise((resolve, reject) => {
    const img = new Image();
    const url = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
    img.onload = () => {
      const canvas = document.createElement('canvas');
      canvas.width = size;
      canvas.height = size;
      const ctx = canvas.getContext('2d');
      if (!ctx) {
        reject(new Error('Canvas context unavailable'));
        return;
      }
      ctx.drawImage(img, 0, 0, size, size);
      canvas.toBlob(async (blob) => {
        if (!blob) {
          reject(new Error('PNG export failed'));
          return;
        }
        const buf = await blob.arrayBuffer();
        resolve(new Uint8Array(buf));
      }, 'image/png');
    };
    img.onerror = () => reject(new Error('SVG render failed'));
    img.src = url;
  });
}

/** Build a valid multi-size Windows .ICO containing PNG frames (32, 64, 128, 256 px). */
export async function downloadIconAsIco(id: AppIconId): Promise<void> {
  const icon = getAppIcon(id);
  const sizes = [32, 64, 128, 256];
  const pngs = await Promise.all(sizes.map((s) => renderSvgToPngBytes(icon.svg, s)));
  const headerSize = 6 + sizes.length * 16;
  const totalBytes = headerSize + pngs.reduce((acc, p) => acc + p.length, 0);
  const out = new Uint8Array(totalBytes);
  const view = new DataView(out.buffer);
  view.setUint16(0, 0, true); // reserved
  view.setUint16(2, 1, true); // type 1 = ICO
  view.setUint16(4, sizes.length, true);

  let offset = headerSize;
  for (let i = 0; i < sizes.length; i++) {
    const s = sizes[i];
    const data = pngs[i];
    const entryOff = 6 + i * 16;
    out[entryOff] = s >= 256 ? 0 : s;
    out[entryOff + 1] = s >= 256 ? 0 : s;
    out[entryOff + 2] = 0;
    out[entryOff + 3] = 0;
    view.setUint16(entryOff + 4, 1, true); // planes
    view.setUint16(entryOff + 6, 32, true); // bit count
    view.setUint32(entryOff + 8, data.length, true);
    view.setUint32(entryOff + 12, offset, true);
    out.set(data, offset);
    offset += data.length;
  }

  const blob = new Blob([out], { type: 'image/x-icon' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `kachaem_${icon.id}.ico`;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  window.setTimeout(() => URL.revokeObjectURL(url), 2500);
}

export function downloadIconAsSvg(id: AppIconId): void {
  const icon = getAppIcon(id);
  const blob = new Blob([icon.svg], { type: 'image/svg+xml;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `kachaem_${icon.id}.svg`;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  window.setTimeout(() => URL.revokeObjectURL(url), 2500);
}
