//
//  IdentifySdk.ts
//  React Native sarmalayıcı — IdentifySDK
//
//  Native köprüyü (IdentifySdkModule) tip-güvenli bir API ile sarar ve birleşik
//  olay akışını (SDKEvent) JS tarafında dinlemeyi sağlar.
//

import {
  NativeModules,
  NativeEventEmitter,
  EmitterSubscription,
} from 'react-native';

const { IdentifySdkModule } = NativeModules;
const emitter = new NativeEventEmitter(IdentifySdkModule);

// MARK: - Olay tipleri (native SDKEvent.toDictionary() ile birebir)

export type SDKEventCategory =
  | 'session'
  | 'module'
  | 'call'
  | 'network'
  | 'error'
  | 'navigation';

export type SDKEventStatus =
  | 'info'
  | 'presented'
  | 'completed'
  | 'failed'
  | 'skipped'
  | 'success'
  | 'abandoned'
  | 'notFound';

export interface SDKEvent {
  /** "session.started", "module.Selfie.completed", "call.ended" ... */
  name: string;
  category: SDKEventCategory;
  status: SDKEventStatus;
  /** İlgili modül (SdkModules rawValue), session/call'da olmayabilir. */
  module?: string;
  /** Kullanıcının o anki / son ekranı. */
  screen?: string;
  sessionId: string;
  timestampMs: number;
  message?: string;
  /** reason, statusSummary, lastScreen ... */
  metadata: Record<string, string>;
}

// MARK: - setupSDK parametreleri

export interface SetupOptions {
  identId: string;
  baseApiUrl: string;
  turnKey: string;
  signLangSupport?: boolean;
  nfcMaxErrorCount?: number;
  /** SdkModules rawValue listesi; boş = backend sırası. */
  selectedModules?: string[];
  wsSecretKey?: string;
  showThankYouPage?: boolean;
  showNFCNotFoundPage?: boolean;
  supportU18?: boolean;
  /** .cer dosyaları uygulama paketinde olmalı. */
  useSslPinning?: boolean;
  /** Sunucudan şifreli gelen MRZ alanlarını (NFC için) çözen anahtar. */
  AESKey?: string;
  // Verilmezse SDK varsayılanı geçerlidir.
  bigCustomerCam?: boolean;
  needCertForNfc?: boolean;
  enableAutoRotateOCR?: boolean;
  ttsEnabled?: boolean;
}

// MARK: - Public API

export const IdentifySdk = {
  /**
   * Oturumu kurar. Başarılıysa SDK ekranlarını tam ekran açar, akışı başlatır ve
   * { result: true } ile çözülür. Nihai sonuç 'session.finished' olayıyla gelir; SDK ekranı
   * akış köke dönünce kendiliğinden kapanır.
   * Hata kodları: E_ARGS (eksik parametre), E_SETUP (kurulum/bağlantı; 120 sn içinde yanıt
   * gelmezse de), E_BUSY (kurulum sürüyor, SDK ekranı açık ya da önceki oturum kapatılıyor;
   * ör. çift dokunma, biraz sonra tekrar deneyin), E_PRESENT (SDK ekranını sunacak view
   * controller yok; açılan oturum kapatılır, 'session.finished' da gelir).
   */
  setupSDK(options: SetupOptions): Promise<{ result: boolean }> {
    return IdentifySdkModule.setupSDK(options);
  },

  /** Birleşik olay akışına abone olur. `subscription.remove()` ile bırakılır. */
  addEventListener(handler: (event: SDKEvent) => void): EmitterSubscription {
    return emitter.addListener('onSDKEvent', handler);
  },

  /**
   * SDK'nın hazır ekranlarının temasını uygular. Native derleme GEREKMEZ —
   * JS reload yeterlidir, bu yüzden renk/logo denemesi saniyeler sürer.
   *
   * Renk değeri "#RRGGBB"; rol renkleri ile fields/sheets renkleri { light, dark } de alır.
   * Köşe "capsule" ya da sayıdır.
   * Dönen `unknownKeys` yazım hatası olan anahtarları listeler.
   */
  setTheme(theme: SDKThemeConfig): Promise<{ result: boolean; unknownKeys: string[] }> {
    return IdentifySdkModule.setTheme(theme);
  },

  /** Renk, yazı tipi, ölçü ve bileşen ayarlarını varsayılana döndürür. `icons` ile verilen görseller kalır. */
  resetTheme(): void {
    IdentifySdkModule.resetTheme();
  },

  /** `session.abandoned` olayını yayar. Oturumu kapatmaz. */
  reportAbandoned(reason?: string): void {
    IdentifySdkModule.reportAbandoned(reason ?? null);
  },
};

// MARK: - Tema tipleri

/** "#RRGGBB" ya da açık/koyu tema için ayrı değerler. */
export type SDKColorValue = string | { light?: string; dark?: string };
/** "capsule" (tam yuvarlak) ya da köşe yarıçapı. */
export type SDKCornerValue = 'capsule' | number;
export type SDKFontValue = { size: number; weight?: SDKFontWeight };
export type SDKFontWeight =
  | 'ultraLight' | 'thin' | 'light' | 'regular'
  | 'medium' | 'semibold' | 'bold' | 'heavy' | 'black';

export interface SDKButtonThemeConfig {
  corner?: SDKCornerValue;
  height?: number;
  verticalPadding?: number;
  horizontalPadding?: number;
  font?: SDKFontValue;
  background?: string;
  foreground?: string;
  borderWidth?: number;
  borderColor?: string;
  shadowColor?: string;
  shadowRadius?: number;
  shadowOffsetY?: number;
  disabledOpacity?: number;
  pressedScale?: number;
  hapticsEnabled?: boolean;
  fullWidth?: boolean;
}

export interface SDKThemeConfig {
  colors?: {
    // Marka paleti: tek renk ("#RRGGBB"), dark verilirse yok sayılır
    primary?: string; primaryDark?: string; primaryLight?: string;
    success?: string; successBright?: string; error?: string;
    accentWarning?: string; divider?: string;
    // Rol renkleri (light/dark ayrı verilebilir)
    pageBackground?: SDKColorValue; moduleBackground?: SDKColorValue; surface?: SDKColorValue;
    title?: SDKColorValue; subtitle?: SDKColorValue; border?: SDKColorValue;
    headerBackground?: SDKColorValue; headerTitle?: SDKColorValue; headerSubtitle?: SDKColorValue;
    headerIcon?: SDKColorValue; headerIconBackground?: SDKColorValue; headerIconBorder?: SDKColorValue;
    progressActive?: SDKColorValue; progressInactive?: SDKColorValue;
    selectedItemBackground?: SDKColorValue; selectedItemText?: SDKColorValue;
    unselectedItemBackground?: SDKColorValue; unselectedItemText?: SDKColorValue;
    [key: string]: SDKColorValue | undefined;
  };
  fonts?: { family?: string | null };
  metrics?: { [key: string]: number };
  buttons?: SDKButtonThemeConfig & {
    styles?: Partial<Record<'primary' | 'cancel' | 'secondary' | 'success', SDKButtonThemeConfig>>;
  };
  navBar?: {
    /** Hazır başlık tasarımı. */
    preset?: 'classic' | 'centered' | 'minimal' | 'prominent';
    height?: number; showsLogo?: boolean; logoSize?: number;
    circleButtonSize?: number; iconSize?: number;
    titleFont?: SDKFontValue; subtitleFont?: SDKFontValue;
    progressHeight?: number; progressSpacing?: number; progressCorner?: SDKCornerValue;
    overlayGradientOpacity?: number; showsDivider?: boolean;
    brandTitle?: string; brandSubtitle?: string;
    titleMode?: 'module' | 'brand' | 'brandWithModule';
    buttons?: { showsBack?: boolean; showsHelp?: boolean; showsMenu?: boolean };
  };
  selection?: {
    cornerRadius?: number; rowMinHeight?: number; checkboxSize?: number;
    checkboxCornerRadius?: number; radioDotSize?: number; checkmarkColor?: string;
  };
  alerts?: {
    cornerRadius?: number; maxWidth?: number; shadowRadius?: number; shadowOffsetY?: number;
    scrimOpacity?: number; iconCircleSize?: number; iconCircleOpacity?: number; showsDivider?: boolean;
  };
  banners?: {
    cornerRadius?: number; shadowRadius?: number; shadowOffsetY?: number;
    iconCircleSize?: number; iconCircleOpacity?: number;
  };
  fields?: {
    cornerRadius?: number; background?: SDKColorValue; borderColor?: SDKColorValue;
    borderWidth?: number; placeholderColor?: SDKColorValue; minHeight?: number;
  };
  sheets?: {
    cornerRadius?: number; handleWidth?: number; handleHeight?: number;
    handleColor?: SDKColorValue; background?: SDKColorValue;
  };
  capture?: {
    maskOpacity?: number; guideStrokeColor?: string; guideLockedColor?: string;
    guideLineWidth?: number; faceAlignedColor?: string; faceIdleColor?: string;
    overlayButtonFill?: string; overlayButtonBorder?: string;
    maskColor?: string; scanLineColor?: string; focusIndicatorColor?: string;
    showsFocusIndicator?: boolean;
  };
  controls?: {
    shutterSize?: number; shutterRingWidth?: number; shutterFill?: string;
    shutterRingColor?: string; recordingColor?: string; progressRingWidth?: number;
  };
  call?: {
    panelCornerRadius?: number; panelBackground?: string; handleColor?: string;
    controlSize?: number; remoteVideoBackground?: string; localPreviewCornerRadius?: number;
  };
  motion?: { transitionDuration?: number; overlayDuration?: number; disabled?: boolean };
  /** Değer, HOST uygulamasının asset kataloğundaki görsel adıdır. */
  icons?: { headerLogo?: string; logo?: string; hamburger?: string; [key: string]: string | undefined };
}

// Bilinen olay adları (switch'lerde tip yardımı için).
export const SDKEventName = {
  sessionStarted: 'session.started',
  sessionFinished: 'session.finished',
  sessionCompleted: 'session.completed',
  sessionFailed: 'session.failed',
  sessionAbandoned: 'session.abandoned',
  callConnected: 'call.connected',
  callEnded: 'call.ended',
} as const;
