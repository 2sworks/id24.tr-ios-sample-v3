# IdentifySDK — React Native Entegrasyonu

Bu rehber, iOS KYC SDK'sı `IdentifySDK` için bir React Native köprü modülünün nasıl kurulacağını
ve SDK'nın olay akışının (SDKEvent) JS tarafında nasıl dinleneceğini anlatır. Köprünün iskelet
dosyaları bu klasörde; kopyalayıp projenize uyarlayabilirsiniz.

> SDK yalnızca iOS'ta çalışır; bu paket yalnız iOS tarafını içerir.
> Bu köprü iOS native tarafını sarar.

---

## 1) Kurulum

`IdentifySDK` bir XCFramework ve Swift Package Manager ile dağıtılıyor.

### Swift Package Manager
React Native projenizin iOS tarafında `Podfile` olsa bile SDK'yı SPM ile ekleyebilirsiniz:
`ios/<App>.xcworkspace` → **File → Add Packages** →

```
https://github.com/2sworks/id24.tr-ios-sdk-spm
```

Dependency Rule'u `Exact Version` yapın (ör. `3.3.1`). 2.x ve 3.x aynı depodan dağıtılıyor;
Xcode'un varsayılan *Up to Next Major* kuralı en son etiketten başladığı için yanlış sürümü
çekebilir. Ayrıntı: [ana README §1](../../../README.md#1-paketi-ekleyin-swift-package-manager).

Paket çalışma zamanı bağımlılıklarını da beraberinde getirir: OpenSSL ve WebRTC.
Uygulama target'ının iOS Deployment Target'ı en az 15.0 olmalı.

### CocoaPods
CocoaPods ile dağıtım yok, SPM kullanın.

### İzinler

`Info.plist`'e kamera, mikrofon, konuşma tanıma ve NFC anahtarlarını ekleyin:

```xml
<key>NSCameraUsageDescription</key><string>Kimlik doğrulama için kamera</string>
<key>NSMicrophoneUsageDescription</key><string>Görüntülü görüşme için mikrofon</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Sesli doğrulama için konuşma tanıma</string>
<key>NFCReaderUsageDescription</key><string>Kimlik/pasaport çipi okuma</string>
<key>com.apple.developer.nfc.readersession.iso7816.select-identifiers</key>
<array><string>A0000002471001</string></array>
```
NFC için `*.entitlements` dosyasına ayrıca `com.apple.developer.nfc.readersession.formats` → `TAG` ekleyin.

---

## 2) Native köprü dosyaları

Bu klasördeki dosyaları aşağıdaki konumlara kopyalayın. Swift ve Obj-C dosyalarını Xcode'da
uygulama target'ına ekleyin: sürükleyip bırakırken "Copy items if needed" ve target kutusunu
işaretleyin (Target Membership açık olmalı).

Köprü dosyaları en az IdentifySDK `3.1.0` ister: `onFinished`, `roomOccupiedMessage` ve tema
köprüsünün kullandığı `SDKTheme.shared.apply` / `resetAppearance` `3.0.0`'da yok.

| Dosya | Hedef | Görev |
|---|---|---|
| `IdentifySdkModule.swift` | `ios/<App>/IdentifySdkModule.swift` | `RCTEventEmitter` köprüsü: `setupSDK` (SDK ekranını sunar, akışı başlatır) + `setTheme` + olay yayını |
| `IdentifySdkModule.m`     | `ios/<App>/IdentifySdkModule.m` | Obj-C `RCT_EXTERN_MODULE` köprü kaydı |
| `IdentifySdk.ts`          | `src/native/IdentifySdk.ts` | JS/TS sarmalayıcı + tip tanımlı `SDKEvent` + `SDKThemeConfig` |
| `../theme.example.json`   | `src/theme/identifyTheme.json` | İsteğe bağlı başlangıç teması; `setTheme` ile gönderilir |

Köprünün JS'e açtığı metotlar:

| JS/TS | Native karşılığı | Ne zaman |
|---|---|---|
| `IdentifySdk.setTheme(config)` → `{ unknownKeys }` | `SDKTheme.shared.apply(dict)` | `setupSDK`'dan önce. JS reload yeterli, derleme gerekmez |
| `IdentifySdk.resetTheme()` | `SDKTheme.shared.resetAppearance()` | Renk, yazı tipi, ölçü ve bileşen ayarlarını varsayılana döndürür. `icons` ile verilen görseller kalır |
| `IdentifySdk.setupSDK(options)` | `coordinator.prepareForSetup()` → `IdentifyManager.shared.setupSDK(...)` → başarıda SDK ekranını (`SDKFlowHostView`) tam ekran sunar ve `coordinator.start()` | Akışı başlatır. Akış köke dönünce ekranı kapatır; sonuç `session.finished` olayıyla gelir |
| `IdentifySdk.addEventListener(h)` | `SDKEventListener` → `RCTEventEmitter` | `setupSDK`'dan önce bağlayın |
| `IdentifySdk.reportAbandoned(reason)` | `IdentifyManager.shared.reportSessionAbandoned(reason:)` | Kullanıcı akışı JS tarafında terk ettiğinde. Yalnız olay yayar, oturumu kapatmaz |

### Örnek uygulamadan kopyalanacaklar (iOS tarafı)

Ekranlar XCFramework'ün içinde olduğu için köprü dosyaları dışında örnekten bir şey almanız
gerekmez. İki istisna var:

| Kaynak | Hedef | Ne zaman |
|---|---|---|
| `IdentifySample/SupportingFiles/*.cer` | `ios/<App>/` + *Copy Bundle Resources* | `useSslPinning: true` ise zorunlu |
| `IdentifySample/Modules/<Modül>/<Modül>CustomView.swift` (kamera kullananlarda ayrıca `IdentifySample/Modules/CustomKit/CustomCameraPreview.swift` + `CustomComponents.swift`) | `ios/<App>/Modules/` | Bir SDK ekranını native tarafta kendi tasarımınızla değiştirecekseniz (`registry.override`). Bu dosya SDK ekranının public API ile yazılmış, çalışan bir kopyasıdır; özelleştirmeyi bunun üzerinde yaparsınız. JS'ten ekran değiştirilemez |

`IdentifySample/Modules/Login/LoginViewModel.swift` ile `App/RootView.swift`'i kopyalamanız
gerekmez ama okuyun: `prepareForSetup()` → `setupSDK` → `start()` sırası ve akışın
`SDKFlowHostView` ile gösterilmesi orada çalışan haliyle duruyor. `IdentifySdkModule.swift` aynı
sırayı izler; SDK ekranını React Native ekranının üstüne tam ekran sunar ve akış bitince kapatır.

JS'ten yapılamayan üç şeyi `IdentifySdkModule.swift` içinde yaparsınız:

| Ne | Nerede |
|---|---|
| Yeni bir görsel (logo) eklemek | iOS asset kataloğu. JS yalnızca görselin adını gönderir (`icons.headerLogo`) |
| Dil ve metin override'ı | `setupSDK` dalının başına `IdentifyManager.shared.setSDKLang(lang:)` ve `SDKLocalization.shared.registerOverrides([.tr: ["IdVerifyTitle": "…"]])` ekleyin. İsterseniz `options.language` alanı ekleyip dili JS'ten geçirin (3 satır) |
| Cihaz yeteneği politikası (TrueDepth ya da NFC yoksa) | bkz. [§3.3](#33-cihaz-yetenekleri--native-tarafta-ayarlanır) |

Köprü başlığına (`<App>-Bridging-Header.h`) şunları ekleyin:

```objc
#import <React/RCTBridgeModule.h>
#import <React/RCTEventEmitter.h>
```

---

## 3) Kullanım (JS/TS)

```ts
import { IdentifySdk, SDKEvent } from './src/native/IdentifySdk';   // proje kökündeki App.tsx'ten

// 1) Olay akışına abone ol — SDK'nın "nerede ne yaptığını" tek akıştan al
const sub = IdentifySdk.addEventListener((event: SDKEvent) => {
  console.log(event.name, event.category, event.status, event.screen);

  switch (event.name) {
    case 'session.started':   /* oturum başladı */ break;
    case 'session.finished':  /* NİHAİ sonuç, oturum başına bir kez:
                                 event.metadata.result    → approved | rejected | neutral | notCompleted | cancelled | error
                                 event.metadata.endReason → agentDecision | userEndedCall | moduleFailed | …
                                 event.metadata.terminateReason / statusSummary → panel kapattıysa birebir */ break;
    case 'session.completed': /* başarıyla kapandı (event.status === 'success') */ break;
    case 'session.failed':    /* başarısız (event.metadata.reason) */ break;
    case 'session.abandoned': /* kullanıcı terk etti (event.metadata.lastScreen) */ break;
  }
});

// 2) Oturumu kur: başarıda SDK ekranı React Native'in üstünde açılır ve akış başlar
await IdentifySdk.setupSDK({
  identId: 'XXXX-XXXX',
  baseApiUrl: 'https://api.example.com/',
  turnKey: 'turn-secret',
  signLangSupport: false,
  nfcMaxErrorCount: 3,
  selectedModules: [],          // boş = backend'in döndürdüğü sıra
  showThankYouPage: true,       // verilmezse köprü false gönderir. false: sonuç ekranı yok, SDK kapanır — sonucu 'session.finished' ile alın
});

// 3) Temizlik — hemen değil: 'session.finished' geldikten sonra ya da ekran kapanırken (unmount)
// sub.remove();
```

`setupSDK`, SDK ekranı açılıp akış başlayınca `{ result: true }` ile çözülür; nihai sonucu
beklemez. Sonuç `session.finished` olayıyla gelir. Akış köke dönünce (sonuç ekranında "Tamam",
ilk ekranda geri, `showThankYouPage: false` ile kapanış) köprü SDK ekranını kendisi kapatır.
`session.finished` işleyicisinde `setupSDK`'yı yeniden çağırmayın; yeni oturumu SDK ekranı
kapandıktan sonra, kullanıcı bir şey yaptığında başlatın ([Oturum Çıkışları §10](../../guides/session-exit.md#10-kurallar-ve-tuzaklar)).

`SetupOptions` ayrıca `useSslPinning`, `AESKey` (sunucudan şifreli gelen MRZ alanları için),
`bigCustomerCam`, `needCertForNfc`, `enableAutoRotateOCR` ve `ttsEnabled` alır; verilmeyenlerde
SDK varsayılanı geçerlidir. Anlamları:
[Sunucu & API Rehberi](../../guides/server-api.md#setupsdk--tam-parametre-referansı). `kpsData`,
`logLevel`, `idCardLang` ve `identCardType` köprüden geçmez; gerekirse `IdentifySdkModule.swift`
içinde ekleyin. SDK `3.2.0` ve üzerinde `signLangPreference` de verilebilir (host'un kendi
ekranında aldığı işaret dili tercihi; verilirse SDK'nın işaret dili ekranı açılmaz): bunun için
`IdentifySdkModule.swift`'teki yorum satırını açın ve alanı `SetupOptions`'a ekleyin.

### Hata kontrolü — `E_SETUP` tuzağı

`setupSDK` geri çağrısındaki hata parametresi hiçbir zaman `nil` gelmez; kurulum başarılıysa
`errorMessages` boş string olur. Köprüde şöyle yazarsanız:

```swift
if let error = error { reject("E_SETUP", ...) }   // YANLIŞ — başarıda da çalışır
```

akış daha başlamadan `E_SETUP` ile reddedilir ve JS tarafında mesajı boş bir hata görürsünüz.
Mesajın dolu olup olmadığına bakın:

```swift
if let message = error?.errorMessages, !message.isEmpty { reject("E_SETUP", message, nil); return }
guard socket?.isConnected == true, roomResponse.result == true else { ... }
```

`IdentifySdkModule.swift` bu kontrolü zaten doğru yapıyor. Kendi köprünüzü yazarsanız aynı deseni
kullanın.

Köprü, kurulum sürerken ya da SDK ekranı açıkken gelen ikinci `setupSDK`'yı (ör. düğmeye çift
dokunma) `E_BUSY` ile reddeder ve geri çağrının yalnız ilkini işler. Bu koruma şart; korumasız
köprüde SDK ekranları üst üste açılabilir.
Geri çağrı 120 sn içinde gelmezse promise `E_SETUP` ile reddedilir. Kendi köprünüzü yazarsanız
bu korumayı da taşıyın; düğmeyi `setupSDK` dönene kadar kapatmanız da iyi olur.

---

## 3.1) Tema — native derleme olmadan

SDK'nın hazır ekranlarının görünümünü JS'ten ayarlarsınız. Renk, logo ya da köşe denerken yeniden
derlemeniz gerekmez; JS reload yeterli.

```ts
const { unknownKeys } = await IdentifySdk.setTheme({
  colors: {
    primary: '#0F172A',
    pageBackground: { light: '#F8FAFC', dark: '#0B1120' },
    selectedItemBackground: '#1D4ED8',
    headerBackground: { light: '#0F172A', dark: '#0B1120' },
    headerTitle: '#FFFFFF',
  },
  navBar: { preset: 'centered', showsDivider: true,     // classic | centered | minimal | prominent
           brandTitle: 'Acme Bank', titleMode: 'brandWithModule' },  // marka: üst satır marka, alt satır adım adı
  buttons: { corner: 12, height: 54, styles: { secondary: { borderWidth: 1 } } },
  icons: { headerLogo: 'my_mark' },   // iOS asset kataloğundaki görsel adı
});

if (unknownKeys.length) console.warn('Tema: tanınmayan anahtar', unknownKeys);
// Değer hatalarının çoğu bu listede görünmez; geçersiz değer varsayılana ya da eski değere döner.

IdentifySdk.resetTheme();   // renk, yazı tipi, ölçü ve bileşen ayarları varsayılana döner; icons kalır
```

Şemanın tamamı `IdentifySdk.ts` içindeki `SDKThemeConfig` tipinde. Bölümler:
`colors`, `fonts`, `metrics`, `buttons`, `navBar`, `selection`, `alerts`, `banners`,
`fields`, `sheets`, `capture`, `controls`, `call`, `motion`, `icons`.

> Başlık çubuğundaki marka işaretinin anahtarı `icons.headerLogo`. `icons.logo` giriş ekranında
> ve kamera ekranlarının üstündeki başlıkta kullanılır.

`icons` değerleri host uygulamanızın asset kataloğundaki görsel adlarıdır. Yeni bir görsel eklemek
native tarafta yapılır; var olan görseller arasında geçişi ve bütün renk ve ölçü ayarlarını ise
JS'ten yaparsınız.

Başlık çubuğundaki geri ve menü düğmelerini `navBar.buttons` ile gizleyebilir, varsayılan kapalı
yardım ("?") düğmesini açabilirsiniz (`showsBack`, `showsMenu`, `showsHelp`). Kendi düğmenizi eklemek ve yardım düğmesine iş bağlamak
Swift closure'ı gerektirdiği için `IdentifySdkModule.swift` içinde yapılır. Ayrıntı:
[Tema Rehberi → Başlık Çubuğu Düğmeleri](../../guides/theming.md#başlık-çubuğu-düğmeleri).

## 3.2) Akışın kapanış animasyonu

SDK akışı kendisi sunmaz ve kendisi kapatmaz; ikisi de host uygulamanın işi. Bu iskelette ikisini
de `IdentifySdkModule.swift` yapar: akışı tam ekran sunar, akış bitince animasyonla kapatır. Ekran
animasyonsuz kapanıyorsa sebep, akışın içinde durduğu görünümün animasyonsuz kaldırılmasıdır.

Sunumu değiştirip akışı React Native'de bir modal içinde gösteriyorsanız:

```tsx
<Modal visible={flowVisible} animationType="slide" presentationStyle="fullScreen">
  {/* akış */}
</Modal>
```

Native tarafta (`IdentifySdkModule.swift`'teki gibi) kendi controller'ınızı sunuyorsanız:

```swift
host.modalPresentationStyle = .fullScreen
host.modalTransitionStyle = .coverVertical     // yukarıdan aşağı kapanış
presenter.present(host, animated: true)
...
host.presentingViewController?.dismiss(animated: true)   // animated: false ANINDA kapatır
```

`host.dismiss` yerine `presentingViewController?.dismiss` kullanılır: host'un üstünde SDK'nın
açtığı bir ekran (ör. bağlantı koptu) kalmışsa `host.dismiss` yalnız onu kapatır, host ekranda
kalır.

Akış içindeki adım geçişlerinin süresini temadan ayarlarsınız:

```ts
await IdentifySdk.setTheme({ motion: { transitionDuration: 0.35 } });
```

## 3.3) Cihaz yetenekleri — native tarafta ayarlanır

Bu ayarlar tema değil, akış politikası; köprüden geçmez. `IdentifySdkModule.swift` içinde
`setupSDK` çağrısından önce ayarlanır:

```swift
// IdentifySdkModule.swift — setupSDK'dan önce
IdentifyManager.shared.faceTrackingFallback = .selfie   // varsayılan
// IdentifyManager.shared.faceTrackingFallback = .skip  // adımı tamamen çıkar
IdentifyManager.shared.selfieWithLivenessTrueDepth = .automatic  // .required | .disabled

SDKHapticConfig.shared.stepFeedbackEnabled = true       // canlılık adım titreşimi (vars. açık)
SDKHapticConfig.shared.stepFeedbackIntensity = 0.6      // 0…1
```

| Ne | Ne zaman devreye girer |
|---|---|
| `faceTrackingFallback` | Cihaz ARKit yüz takibini desteklemiyorsa (TrueDepth kamerası olmayan A11 ve öncesi). `livenessDetection` / `selfieWithLiveness` yerine ne konacağını belirler: `.selfie` (varsayılan) ya da `.skip` |
| `selfieWithLivenessTrueDepth` | Selfie + canlılık ekranının derinlik kamerasını nasıl kullanacağı: `.automatic` (varsayılan), `.required` (yalnızca TrueDepth kamerası olan cihazlarda), `.disabled` (ARKit kullanılmaz, Vision ile her cihazda çalışır ama derinlik kontrolü olmaz). [Ayrıntı](../../../IdentifySample/Modules/SelfieWithLiveness/SelfieWithLiveness.md#truedepth-modu) |
| NFC | iPad'de ve NFC'siz iPhone'larda modül kendiliğinden çıkarılır ve panele `NFCStatus = notAvailable` gider. `setupSDK(..., showNFCNotFoundPage: true)` verilirse modül akışta kalır ve NFC ekranı açılır (ayrı bilgi sayfası yok) |
| `SDKHapticConfig` | Çekim sırasındaki artan titreşim ve canlılık adımlarındaki titreşim; ikisi de kapatılabilir |

JS tarafında bu durumları olaylardan takip edersiniz: yüz takibi yoksa atlanan adım
`module.<Modül>.skipped`, NFC yoksa `module.Mrz & Nfc Screen.notFound` olarak gelir.

SDK iPhone ve iPad'de çalışır. Ekranlar dikey konuma göre tasarlandı, yönü SDK kilitlemez;
dikey kalması için Info.plist'te yalnız dikey konumu seçin.
Ayrıntı: [iPad Desteği](../../guides/ipad-support.md).

## 4) Olay (SDKEvent) yapısı

Köprü, native `SDKEvent.toDictionary()` çıktısını değiştirmeden JS'e iletir:

```ts
interface SDKEvent {
  name: string;        // "session.started", "module.Selfie.completed", "call.ended"
  category: 'session' | 'module' | 'call' | 'network' | 'error' | 'navigation';
  status: 'info' | 'presented' | 'completed' | 'failed'
        | 'skipped' | 'success' | 'abandoned' | 'notFound';
  module?: string;     // "Selfie", "Mrz & Nfc Screen" ...; error.shown'da kısa ad ("nfc")
  screen?: string;     // kullanıcının o anki/son ekranı
  sessionId: string;
  timestampMs: number;
  message?: string;
  metadata: Record<string, string>;  // reason, statusSummary, lastScreen ...
}
```

### SDK nerede ne yapıyor — olay akış tablosu

| Olay adı | Kategori | Ne zaman | Anlam |
|---|---|---|---|
| `session.started` | session | `setupSDK` | Oturum başladı |
| `module.<Modül>.presented` | module | Ekran açıldığında | Kullanıcı o ekranda (lastScreen güncellenir) |
| `module.<Modül>.completed` | module | Modül bittiğinde | Adım başarıyla tamamlandı |
| `module.<Modül>.failed` | module | Modül hata verdiğinde | Adım başarısız |
| `module.<Modül>.skipped` | module | Modül atlandığında | Adım atlandı |
| `module.<Modül>.notFound` | module | Cihazda NFC yoksa | Adım bu cihazda yapılamaz |
| `call.connected` | call | Çağrı çalmaya başladığında | Temsilci arıyor; kullanıcı yanıtlamasa da gelir |
| `call.ended` | call | Sunucudan `endCall` ya da `terminateCall` geldiğinde | Görüşme bitti. `metadata.reason` ve `metadata.statusSummary` yalnız `terminateCall`'da dolar |
| `session.finished` | session | Oturum nasıl biterse bitsin, bir kez | Nihai sonuç: `metadata.result`, `endReason`, `terminateReason`, `statusSummary`, `lastModule` (3.1.0) |
| `session.completed` | session | `result == approved` | Oturum başarıyla kapandı (status `success`) |
| `session.failed` | session | `rejected` · `neutral` · `notCompleted` · `error` | Oturum başarısız kapandı |
| `session.abandoned` | session | `cancelled` | Kullanıcı ya da host çıktı (metadata.lastScreen kullanıcının kaldığı ekran) |

Görüntülü görüşme adımının `module.Call Wait Screen.<durum>` olaylarının kategorisi `call`.

Metadata anahtarlarının tamamı: [Event Sistemi → Oturum Sonucu Olayları](../../guides/events.md#oturum-sonucu-olayları-310) · bütün çıkış yolları ve kapanıştan sonra yönlendirme: [Oturum Çıkışları](../../guides/session-exit.md#95-react-native--flutter).

> Bu olay akışı SDK'daki `IdentifyTrackingListener`'ın yanına eklendi, onun yerini almadı.
> Mevcut entegrasyonlar olduğu gibi çalışmaya devam eder.
