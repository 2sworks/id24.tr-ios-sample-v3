# IdCardOVD — Kimlik Tarama + Hologram Doğrulama

IdCard'ın güvenlik seviyesi yükseltilmiş hali. Fotoğraf çekmekle kalmaz: kamera akışını
canlı analiz ederek belgenin **optik değişken öğelerini (OVD — hologram)** doğrular.
Parlama (glare), doku (texture) ve gökkuşağı (rainbow) skorları **cihaz üzerinde** hesaplanır;
fotokopi ya da ekran görüntüsüyle yapılan sahtecilik denemeleri bu adımda elenir.

← [Modül İndeksi](../Modules.md) · [README](../../../README.md)

---

## Bir Bakışta

| | |
|---|---|
| Backend key | `SdkModules.idcard_w_ovd` |
| Rota | `SDKModuleRoute.idCardOVD` |
| Drop-in view | `SDKIdCardOVDView` |
| ViewModel | `SDKIdCardOVDViewModel` |
| Dış dünya | Cihazda skor analizi + **HTTP** (`uploadIdPhoto`) |
| Ses anahtarı | `IdCardOVDTts` (seçim ekranı), `OvdScanFrontSide` (çekim başı) |

## Kullanıcı Ne Yaşar?

0. **Belge tipi seçim ekranı** açılır (IdCardView deseni): **Çipli Kimlik** ya da **Pasaport**.
   Seçime göre çekim akışı belirlenir. (Host `SDKIdCardOVDView(documentType:)` ile bu ekranı atlayabilir.)
   OVD `setupSDK(identCardType:)` listesini okumaz; o listede pasaport olmasa da iki tip de
   sunulur. Satırları yalnız `SDKDocumentSelectionConfig.shared.ovd.options` daraltır.
1. Belgeyi çerçeveye hizalar; SDK kareleri canlı değerlendirir (dikdörtgen/coverage + netlik +
   görüntü ve cihaz sabitliği + parlama oranı). Uygun olunca **otomatik** yüksek-çözünürlüklü
   fotoğraf çekilir. Çekilen kare bulanıksa (still netlik tabanının altında) kullanıcıya
   göstermeden en fazla iki kez yeniden çekilir.
2. (Yalnız kimlik) Hologram adımında torch açılır ve belgeyi hafifçe eğip çevirmesi istenir —
   gökkuşağı efekti ölçülür (`rainbowProgress` doluyor, baseline'a göre delta). Efekt yakalanınca
   çekim **belge sakinleşince** alınır (en az 0.75 sn, en çok 2.5 sn); bu sırada çerçevede belge
   görünmüyorsa (kart çekildi, renkli başka bir yüzey girdi) adım sıfırlanır — ölçüm ilk yüzde
   onaylanan belgenin çerçevede kalmasını şart koşar.
3. (Yalnız kimlik) arka yüz hizalanır. **MRZ okunana kadar** yakalama tetiklenmez. Kart çerçevede,
   net ve sabit olarak 4 sn kalırsa MRZ okunmadan da çekilir; yanlış yüz OCR'da reddedilir.
4. Adımlar (`OVDStep`) sırayla tamamlanır; her yakalama sunucuya yüklenir. Son adım bitince
   akış otomatik ilerler.

**Adım sayısı belge tipine göre:**
- **Kimlik** → ön → **flaşlı ön (hologram)** → arka  (3 adım)
- **Pasaport** → ön (veri sayfası) → **flaşlı ön (hologram)**  (2 adım — yalnız **arka yüz** çalıştırılmaz)

Her adım geçişinde yönerge hem ekranda gösterilir hem de (TTS açıksa) seslendirilir — UIKit
referans akışının davranışının aynısı. **TTS kapalıysa** yalnız ekran metni yönlendirir.

### Belge Tipi — Pasaport (sadece ön yüz)

Pasaportun tek veri sayfası olduğu için **arka yüz adımı yoktur** — ama flaşlı (hologram) adımı
kimliktekiyle **aynı şekilde çalışır**: `ön (veri sayfası) → flaşlı (hologram) → tamamlandı` (2 adım).
Ön yüz upload'ı `type=passport` + `doc_type=passport`; flaşlı adım `type=passportOvd` ile yüklenir
(sokette `uploadPassportOvd`).

```swift
SDKIdCardOVDView(documentType: .passport)   // seçim ekranını atlar, doğrudan pasaport çekimi
// veya VM ayarı:
let vm = SDKIdCardOVDViewModel(); vm.documentType = .passport
```

Standart drop-in `SDKIdCardOVDView()` ise **önce belge tipi seçim ekranı** gösterir; kullanıcı
Kimlik/Pasaport seçince ilgili akış başlar.

`documentType` ayarlanınca `IdentifyManager.selectedCardType` otomatik güncellenir. Çekim başlayınca
`notifyCaptureStarted()` WS location'ı "Passport OVD" yapar (kimlikte "Id Card OVD"). Kimlik
varsayılandır (`.idCard`).

---

## Hazır Ekranla Kullanım (Drop-in)

Hiçbir şey yazmayın; rota gelince `SDKIdCardOVDView` çizilir.

---

## Hazırlık Ekranı (Belge Türü Seçimi)

`SDKDocumentSelectionConfig.shared.ovd` ile ayarlanır — `setupSDK`ten önce yazın:

```swift
SDKDocumentSelectionConfig.shared.ovd.showsScreen = false     // ekranı tamamen kaldır
SDKDocumentSelectionConfig.shared.ovd.defaultType = .passport // kaldırıldığında kullanılacak tip
SDKDocumentSelectionConfig.shared.ovd.options = [.idCard]     // ekrandaki satırlar ve sıraları
SDKDocumentSelectionConfig.shared.ovd.speaksOnScreen = false  // yalnız bu ekranın sesli yönergesi sussun
SDKDocumentSelectionConfig.shared.ovd.autoSkipSingleOption = false  // tek seçenekte de ekranı göster
```

| Alan | Varsayılan | Anlam |
|---|---|---|
| `showsScreen` | `true` | `false` → ekran hiç açılmaz, doğrudan çekime girilir |
| `options` | `[.idCard, .passport]` | Ekrandaki satırlar, yazdığınız sırayla. OVD yalnız bu iki tipi destekler, `identCardType`'a bakmaz. Listedeki başka bir tip log yazılmadan düşer. Yazdığınız tiplerin hiçbiri desteklenmiyorsa iki tip de gösterilir ve durum `sdk_logs`a yazılır |
| `defaultType` | `nil` | Ekranda ilk seçili gelen / ekran atlandığında kullanılan tip. `nil` → `options` içindeki ilk tip |
| `speaksOnScreen` | `true` | `false` → yalnız bu ekran okunmaz, çekim adımları okunmaya devam eder |
| `autoSkipSingleOption` | `true` | Geriye tek seçenek kaldığında ekran atlanır |

**Ekran atlandığında ne gönderilir?** `stepChanged / location: "documentSelection"` **gitmez**;
onun yerine çekim konumu (`Id Card OVD` / `Passport OVD`) **modül açılır açılmaz** gider. OVD
akışında `setDocType` isteği hiçbir zaman atılmaz — panel belge türünü bu `stepChanged`ten okur.

`SDKIdCardOVDView(documentType:)` init'i de aynı davranışı kullanır: artık çekim konumunu açılışta
gönderir (önceden hiç göndermiyordu).

## Kendi Tasarımınızla (Override)

> **Çalışan tam örnek:** [IdCardOVDCustomView.swift](IdCardOVDCustomView.swift) — SDK ekranının yalnızca public API ile yazılmış birebir karşılığı. Değişiklik yapmadan takıldığında SDK ekranıyla aynı sonucu verir; özelleştirme bu dosya üzerinde yapılır. Takmak için: `registry.override(.idCardOVD) { IdCardOVDCustomView() }`
>
> Paylaşılan parçalar (kamera önizlemesi, video görünümü, banner) [CustomKit](../CustomKit/) klasöründedir. Örnek uygulamada hamburger menü → **Modül Özelleştirme → Tam Özel Ekranlar** ile açılıp kapatılır.


OVD, kamerayı SDK'dan en çok isteyen modüldür: VM kararı verir, **kamerayı siz sürersiniz**.
Aşağıdaki kancaların hepsi bağlanmadan otomatik çekim çalışmaz.

| Kanca | Yön | Bağlanmazsa |
|---|---|---|
| `ingest(ciImage:roi:)` | host → VM, her kare | Hiçbir analiz yapılmaz |
| `onRequestCapture` → `handleCaptured(_:roi:)` | VM "çek" der, host fotoğrafı verir | **Çekim olmaz** |
| `onSetTorch` | VM → host | Hologram adımında fener yanmaz, gökkuşağı ölçülemez |
| `startMotion()` / `stopMotion()` | host → VM | IMU sabitlik kapısı hiç açılmaz |
| `motionFeed` | host → VM, her kare (`CVPixelBuffer`) | Görüntü sabitlik kapısı atlanır, yalnız IMU'ya bakılır — elde eğilen kartta bulanık kare riski |
| `onRequestLensSwitch` | VM → host | İsteğe bağlı: çok yakın belgede lens geçişi yok |
| `onRequestFocusNudge`, `focusProbe` | VM ↔ host | İsteğe bağlı: aktif odak dürtmesi ve "uzaklaştırın" yönergesi yok |

`roi`, kılavuz çerçevenizin **kamera karesi koordinatındaki** karşılığıdır (`CIImage.extent`
içinde). Ekrandaki çerçeveyi önizlemenin `aspectFill` ölçeğiyle kareye çevirin; yanlış `roi`
belge tespitini ve kırpmayı kaydırır.

```swift
registry.override(.idCardOVD) { MyOVDView() }

struct MyOVDView: View {
    @EnvironmentObject var coordinator: SDKFlowCoordinator
    @StateObject private var vm = SDKIdCardOVDViewModel()
    let camera = MyCamera()                              // AVCaptureSession + foto çıkışı

    var body: some View {
        ZStack {
            MyCameraPreview(camera: camera)
            MyGuide(detected: vm.guideDetected, progress: vm.rainbowProgress)
            Text(vm.instruction)
        }
        .onAppear {
            vm.onCompleted       = { coordinator.advanceToNextModule() }      // ✅
            vm.onSkipRequested   = { coordinator.skipCurrentModule() }
            vm.onFlowFailed      = { coordinator.finishFlowAsFailed() }
            vm.onRequestCapture  = { camera.capturePhoto() }                  // ✅ zorunlu
            vm.onSetTorch        = { camera.setTorch($0) }                    // ✅ zorunlu (hologram)
            let motion = vm.motionFeed
            camera.onPixelBuffer = { motion($0) }            // ✅ önerilir — her kare, kamera kuyruğu
            camera.onFrame = { ci in vm.ingest(ciImage: ci, roi: camera.roi(for: ci)) }  // ana thread, ~0.18 sn
            camera.onPhoto = { ci in vm.handleCaptured(ci, roi: camera.roi(for: ci)) }
            camera.start(); vm.startMotion()
        }
        .onDisappear { vm.stopMotion(); camera.stop() }
        .idErrorAlert($vm.errorMessage, onDismiss: { vm.consumePendingAlertAction() })   // ✅ zorunlu
    }
}
```

- `ingest` ve `handleCaptured` **ana iş parçacığından** çağrılır (VM `@MainActor`). SDK'nın
  kendi kamerası `ingest`'i ~0.18 sn'de bir çağırır; hologram analizi karede pahalı olduğundan
  siz de benzer bir seyreltme uygulayın.
- `motionFeed` ise **her kareyle, kamera kuyruğunda** çağrılır — seyreltmeden önce.
- Yükleme, adım geçişi ve fener kararları VM'dedir; `advance()` elle çağrılmaz.

> ❌ **Bypass yapmayın:** Skorları kendiniz hesaplayıp upload'u atlamayın —
> `ingest` → `handleCaptured` zincirini kullanın, aksi halde OVD doğrulaması
> backend'e hiç ulaşmaz. Kural: [bypass yok](../../../docs/guides/customization.md#bypass-yok-kuralı).

---

## ViewModel Referansı — `SDKIdCardOVDViewModel`

### Tip
```swift
public enum OVDStep: Int, CaseIterable {
    case frontAlign, ..., completed
    public var isCompleted: Bool { self == .completed }
}
```

### State (`@Published`, salt-okunur)
| Üye | Tip | Anlam |
|---|---|---|
| `step` | `OVDStep` | Mevcut adım |
| `canContinue` | `Bool` | Devam edilebilir mi |
| `isUploading` | `Bool` | Yükleme sürüyor mu |
| `rainbowProgress` | `Double` | Hologram adımı ilerlemesi |
| `guideDetected` | `Bool` | Çerçeve yeşil (yakalama koşulu tuttu) |
| `instruction` | `String` | Anlık ekran talimatı (adım/gating'e göre değişir) |
| `debugLive` | `DebugLive?` | Kapıların anlık değerleri (belge, hareket, IMU, hizalama, gökkuşağı, odak, netlik); tanılama ekranı için, üretimde `nil` bırakılabilir |

### Ayar
| Üye | Varsayılan | Anlam |
|---|---|---|
| `documentType` | `.idCard` | `.idCard` (ön→hologram→arka) / `.passport` (ön→hologram, arka YOK) |
| `requiresHologramStep` | `true` | Hologram adımı zorunlu mu |
| `onRequestCapture` / `onSetTorch` | `nil` | Drop-in View kameraya bağlar; özel View'da siz bağlarsınız |

### Hesaplanan
| Üye | Anlam |
|---|---|
| `progress: Double` | Genel ilerleme (0–1) |
| `instruction: String` | Mevcut adımın kullanıcı talimatı |
| `selectionOptions: [OVDDocumentType]` | Seçim ekranında çizilecek satırlar |
| `initialDocumentType: OVDDocumentType` | İlk seçili gelen / ekran atlanırsa kullanılan tip |
| `skippedDocumentType: OVDDocumentType?` | Ekran atlanacaksa o tip, gösterilecekse `nil`. Atlandığında `documentType`ı bununla ayarlayıp `onAppear`da bir kez `notifyCaptureStarted()` çağırın, `notifyDocumentSelectionShown()` **çağırmayın** |

### Metotlar
| Metot | Etki |
|---|---|
| `ingest(ciImage:roi:)` | Canlı kareyi değerlendirir (glare/texture/rainbow skorları) |
| `handleCaptured(_:roi:)` | `onRequestCapture` sonrası çekilen fotoğrafı işler ve yükler |
| `startMotion()` / `stopMotion()` | IMU sabitlik ölçümünü başlatır / durdurur |
| `motionFeed` | Kare-farkı hareket ölçeri besleyicisi: `(CVPixelBuffer) -> Void`, kamera kuyruğundan çağrılabilir |
| `forceCapture(ciImage:roi:)` | Canlı kapıları beklemeden kareyi işler ve yükler. Hizalama adımlarında çekim anında telefon kımıldarsa çekimi iptal eder. Kare bulanıksa yeniden çekim ister, iki yeniden çekimden sonra kareyi yine yükler |
| `capture(image:)` | Verilen `UIImage`'ı aktif adım için yükler (ön ve arka yüzde önce OCR); canlı analiz ve kırpma yapılmaz |
| `advance()` | Sonraki adım; son adımda **`onCompleted?()`** |
| `reset()` | Akışı başa alır |
| `requestSkip()` | `onSkipRequested?()` tetikler |

### Closure'lar
| Üye | Ne zaman |
|---|---|
| `onCompleted: (() -> Void)?` | Tüm OVD adımları + yükleme bitti |
| `onSkipRequested: (() -> Void)?` | Atlama istendi |
| `onRequestCapture: (() -> Void)?` | Kapılar tuttu — host fotoğraf çekip `handleCaptured` çağırmalı |
| `onSetTorch: ((Bool) -> Void)?` | Feneri aç/kapat (hologram adımı) |
| `onRequestLensSwitch: (() -> Void)?` | Belge çok yakın — sonraki lense geç (isteğe bağlı) |
| `onRequestFocusNudge: (() -> Void)?` | Netlik gelmiyor — tek atış odak turu başlat (isteğe bağlı) |
| `focusProbe: (() -> (Bool, Float, Int?, Bool))?` | Odak durumu: ayarlıyor mu, `lensPosition`, asgari odak mm, yakın sınırda mı (isteğe bağlı) |
| `onFlowFailed: (() -> Void)?` | Karşılaştırma hakkı tükendi, atlama kapalı → `coordinator.finishFlowAsFailed()` |

## Sinyal Zinciri — Perde Arkası

```
ingest(ciImage:roi:)  → Vision(VNDetectRectangles) + ovdTextureMean + ovdColorMetrics(whiteOut)
                        + kare-farkı hareket ölçeri ∧ CMMotion sabitlik + (arka) probeMRZPresence
                        + (hologram) belge süreklilik kapısı + ovdRainbowMaxScoreDetailed
                        → readyScore histerezis → uygun olunca onRequestCapture (kamera fotoğraf çeker)
handleCaptured(_:roi:) → processCaptured + (front/back) startFrontIdOcr/startBackIdOcr + uploadIdPhoto [HTTP]
advance()  (son adım) → onCompleted?()  → host: coordinator.advanceToNextModule() [modulePresented]
```

> Sesli yönerge adım geçişlerinde `SDKSpeechService.shared.speak(_:in: .idcard_w_ovd)` ile verilir
> (ayrı synthesizer YOK). TTS kapalıysa sessizdir; ekran metni her hâlde görünür.

## Host VM ile Gözlem (Composition)

```swift
@MainActor
final class IdCardOVDHostViewModel: HostModuleViewModel {
    let sdk = SDKIdCardOVDViewModel()
    override init() {
        super.init(); bridge(sdk)
        sdk.onCompleted     = { [weak self] in self?.log("ovd_done") }
        sdk.onSkipRequested = { [weak self] in self?.log("ovd_skip") }
    }
    var instruction: String { sdk.instruction }
    var progress: Double { sdk.progress }
}
```

---

## Sesli Okuma (Read-Aloud)

Hazır ekran yönergeyi kendisi okur: seçim ekranında `IdCardOVDTts` (`speaksOnScreen` açıksa),
çekim başında `OvdScanFrontSide`. `SDKFlowHostView` bu modülü otomatik okumaz. Kendi ekranınızda
`SDKSpeechService.shared.speak(.idCardOVDTts, in: .idcard_w_ovd)` ve
`speak(.ovdScanFrontSide, in: .idcard_w_ovd, whenCameraReady: true)` çağırın
([IdCardOVDCustomView.swift](IdCardOVDCustomView.swift) bunu yapar).

```swift
SDKSpeechConfig.shared.setMode(.native, for: .idcard_w_ovd)        // Siri/sistem sesi
// veya kendi kaydınız: bundle'a IdCardOVDTts.m4a koyun →
SDKSpeechConfig.shared.audioBundle = Bundle.main
SDKSpeechConfig.shared.setMode(.customAudio, for: .idcard_w_ovd)   // dosya yoksa native'e düşer
```

Metni ezmek: `SDKLocalization.shared.setOverride(key: .idCardOVDTts, language: .tr, value: "...")`
· Tüm ayrıntı: [ReadAloud](../ReadAloud.md)

## Sık Sorulanlar & Dikkat Edilecekler

- **Hologram adımı atlanabilir mi?** `requiresHologramStep = false` — düşük donanımlı
  cihaz senaryoları için.
- **Performans:** `ingest` her karede çağrılır ve pahalıdır; kamera frame rate'ini makul
  tutun (ör. 15–30 fps yeterli).
- **Skorlar takılıyorsa:** Işık koşulları kritik — kullanıcıya parlamayı azaltacak yönerge
  verin; gerekirse `forceCapture` ile kilitlemeyi kırın.
- **Yardım (?) düğmesi:** 3.3.0'dan beri varsayılan kapalı. Yalnız bu ekranda açmak için
  `SDKTheme.shared.navBar.routeButtons[.idCardOVD] = SDKNavBarButtons(showsHelp: true)`. SDK düğmeye işlev
  bağlamaz, `onHelp` vermezseniz basılınca bir şey olmaz;
  işlev vermek ya da kendi düğmenizi eklemek için [Başlık Çubuğu Düğmeleri](../Modules.md#başlık-çubuğu-düğmeleri).
