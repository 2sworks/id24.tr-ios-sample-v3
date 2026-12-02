# IdentityScanner — Gerçek Zamanlı Belge Tarama Motoru

IdentityScanner, SDK'nın içindeki kamera tabanlı belge tarama motorudur. Kimlik ekranındaki
davranışların hepsi buradan gelir: belge dörtgenini canlı yakalama, alan alan OCR (TCKN, ad-soyad,
doğum tarihi...), MRZ okuma, perspektif düzeltme ve TCKN/MRZ doğrulaması. Bunların hepsi cihaz
üzerinde çalışır.

Motoru iki yoldan kullanırsınız:

1. Dolaylı: [IdCard](../../IdentifySample/Modules/IdCard/IdCard.md) ve
   [AddressConfirm](../../IdentifySample/Modules/AddressConfirm/AddressConfirm.md) modüllerinin hazır
   ekranları bu motoru zaten kullanır. Sizin bir şey yapmanız gerekmez.
2. Doğrudan: `IdentityScannerView`'ı kendi ekranlarınıza bağımsız bir bileşen olarak koyarsınız.
   Bu, KYC akışı dışındaki işler içindir (form ön-doldurma, belge arşivleme...).

Gereksinim: iOS 15+.

← [README'ye dön](../../README.md) · İlgili: [Özelleştirme](customization.md) · [Tema](theming.md)

---

## Kurulum — Tek Satır

Uygulama açılırken profilleri ve doğrulayıcıları kaydedin:

```swift
IdentityScanner.setup()   // profiller + TCKN/MRZ doğrulayıcıları (turkishIDFront/Back id ile kaydedilmez)
```

Kayıt arka planda yapılır, `setup()` bitmesini beklemez. Hemen ardından başlayan bir
`scan(profileID:)` çağrısı `.profileNotFound` alabilir.

## Hızlı Başlangıç

```swift
IdentityScannerView(profile: .turkishIDFront) { result in
    switch result {
    case .success(let doc):
        let tckn = doc.fields["tckn"]?.value          // alan bazlı erişim
        let cropped = doc.croppedImage                 // köşeler bulunduysa perspektif düzeltilmiş
        print("Geçerli mi:", doc.isValid)              // TCKN checksum vb. doğrulamalar
    case .failure(let error):
        print("Tarama hatası:", error)                 // kamera izni yok ya da kamera açılamadı
    }
}
```

Kullanıcı belgeyi çerçeveye tutar. Kareler sabitlenince motor fotoğrafı kendisi çeker (gerekirse
elle çekim düğmesi çıkar), alanları okur, doğrular ve sonucu döndürür.

---

## Hazır Profiller

Profil, bir belgenin nasıl taranacağını tarif eder: strateji, alan bölgeleri ve anahtar kelime
kapısı.

| Profil | Strateji | Ne yapar |
|---|---|---|
| `.turkishIDFront` | `visionText` | TC kimlik ön yüz: TCKN, soyad, ad, doğum tarihi, belge no, son geçerlilik tarihi. Alanlar bölgesel OCR ile okunur |
| `.turkishIDBack` | `mrzTurkishID` | TC kimlik arka yüz: anne adı, baba adı ve veren makam basılı etiketlerine göre bulunur (`labelAnchor`); MRZ kuralı `.td1`, zorunlu, `.presence` |
| `.turkishID` | `mrzTurkishID` | Ön ve arka yüzün birleşik anahtar kelime kümesi. MRZ'yi ayrıştırır; TCKN, soyad ve ad zorunlu |
| `.passport` | `mrzPassport` | Pasaport veri sayfası (TD3 MRZ); iki yönde de tutulabilir, yön uyarısı çıkmaz |
| `.turkishDrivingLicense` | `visionText` | TR ehliyet |
| `.bankCard` | `visionText` | Banka kartı |
| `.a4Document` | `visionText` | A4 sayfa. Bütün metni okur, alan çıkarmaz |
| `.generic` | `imageOnly` | Serbest belge. Alan çıkarmaz, düzgün kırpılmış görsel verir (AddressConfirm bunu kullanır) |

Anahtar kelime kapısı (keyword gating): profildeki `keywordSet` içindeki ibareler ("TÜRKİYE
CUMHURİYETİ / KİMLİK KARTI" gibi) görünmeden çekim yapılmaz. Böylece masadaki rastgele bir
dikdörtgen kimlik sanılmaz.

## Kendi Profiliniz

`DocumentProfile` `Codable` olduğu için profili JSON'dan da yükleyebilirsiniz. Sunucudan profil
indirerek uygulamayı güncellemeden yeni bir belge tipini destekleyebilirsiniz:

```swift
let profile = DocumentProfile(
    id: "my.company.badge",
    displayName: "Personel Kartı",
    strategy: .visionText,
    fields: [
        FieldDescriptor(key: "sicilNo",
                        pattern: #"\b[A-Z]{2}\d{6}\b"#,
                        valueType: .number,
                        isRequired: true,
                        regionOfInterest: FieldRegion(x: 0.05, y: 0.60, width: 0.5, height: 0.15))
    ],
    keywordSet: DocumentKeywordSet(keywords: [DocumentKeyword(variants: ["PERSONEL"])])
)
// veya: try DocumentProfile(decoding: jsonData)
```

`FieldRegion` normalize koordinat kullanır (0–1). Alan yalnızca belgenin o bölgesinde aranır; bu
hem hızı hem isabeti belirgin biçimde artırır. Alanı sabit bir bölge yerine basılı etikete göre
bulmak için `labelAnchor: LabelAnchor(variants: ["ANNE ADI", "MOTHER'S NAME"], direction: .below)`
verin. Belge çerçeveyi tam doldurmasa da bölge kaymaz.

### Neyin çekimi beklettiğine profil karar verir

Otomatik çekim iki şeye bakar ve ikisi de profilden okunur:

| Ne | Nasıl ayarlanır | Etkisi |
|---|---|---|
| Basılı alan | `FieldDescriptor.isRequired` | `true`: alan okunmadan çekim yapılmaz. `false`: okunursa sonuçta döner, çekim onu beklemez |
| MRZ | `DocumentProfile.mrz: MRZRequirement?` | `nil`: MRZ aranmaz. `isRequired: false`: okunur ama beklenmez. `true`: `level`'a göre beklenir |

`MRZRequirement(format:isRequired:level:issuingState:)` parametreleri:

- `format`: `.td1` (kimlik, 3×30) ya da `.td3` (pasaport, 2×44).
- `issuingState`: kartı veren ülkenin MRZ kodu, ör. `"AZE"`. Yalnız `.td1`'de kullanılır,
  varsayılan `"TUR"`. Türkiye dışındaki kartta TC kimlik no sağlaması aranmaz; ICAO kontrol
  haneleri (belge no, tarihler, birleşik) tutmalıdır.
- `level`: `.presence` MRZ'nin okunabilir görünmesi: belge no, doğum ve geçerlilik tarihi kendi
  kontrol haneleriyle tutmalı, ad satırı `SOYAD<<AD` yapısında görülmeli; kimlikte (`.td1`) ayrıca
  TC kimlik no sağlamasıyla okunmalı ve birleşik kontrol hanesi tutmalı. Her satır tam boy okunmalı
  (kimlikte 30, pasaportta 44 karakter, ±1). Aynı okuma iki ayrı
  karede gelmeli. Bir kısmı kapalı MRZ bu şartı karşılamaz. `.parsed` ise belge no, doğum tarihi
  ve geçerlilik tarihinin ayrıştırılmasını ister.

MRZ'nin başka bir okumayla uyuşması da istenebilir: `ScannerConfiguration.expectedMRZValues`.
Anahtarlar `documentNumber`, `tckn`, `birthDate` ve `expirationDate` (YYAAGG), `surname`,
`givenNames`, `sex` (`M`/`F`), `nationality`. MRZ ancak bu değerlerle aynıysa okunmuş sayılır;
çekilen fotoğraftaki MRZ de aynı kontrolden geçer. Adlar Türkçe harfler MRZ'deki karşılığına
çevrilerek karşılaştırılır (Ş→S, İ→I). Boş ya da verilmeyen anahtar karşılaştırılmaz, değer
MRZ'den gelir. SDK'nın kimlik ekranı arka yüzde buraya ön yüzde okunanları koyar; uyuşmazsa
otomatik çekim olmaz, "Kimlik bilgileri okunamıyor" çıkar, Manuel Çek açık kalır.
3.3.0'dan itibaren kendi kimlik ekranınızdaki `IdentityScannerView` da, bu değeri vermediyseniz, TC
kimlik arka yüzünde aynısını yapar ([Hızlı çekim ve çerçeve](#hızlı-çekim-ve-çerçeve));
`ScannerConfiguration.fastIdCaptureEnabled = false` bunu kapatır.

```swift
var configuration = ScannerConfiguration.idBack
configuration.expectedMRZValues = ["tckn": "11717252118", "birthDate": "940107"]
```

TC kimlikte MRZ karşılaştırmasının iki istisnası vardır:

- Bütün kontrol hanelerinden geçen MRZ, verilen değerden belge no, doğum ya da son geçerlilik
  tarihinde tek karakterle ayrılıyorsa ve o alanın kontrol hanesi verilen değeri reddediyorsa yine
  okunmuş sayılır (ön yüz yanlış okunmuştur). MRZ'deki değer geçerli olur, fark loga yazılır.
- Otomatik çekimde MRZ'nin kontrol haneleri ve TC kimlik no sağlaması tutuyorsa belge no, TCKN ve
  iki tarih yeter; adlar uyuşmasa da MRZ okunmuş sayılır. Bu durumda ad, cinsiyet ve uyruk MRZ'den
  alınmaz.

Kesin MRZ okuması çekimden sonra yapılır. Canlı kural yalnızca çekimin ne zaman yapılacağına
karar verir.

`.mrzTurkishID` stratejili bir profil `mrz` vermezse eski kural uygulanır
(`MRZRequirement.legacyTurkishID`: `.td1`, zorunlu, `.parsed`). JSON profilde `mrz` anahtarı yoksa
da aynısı olur.

### Hazır profili değiştirmek — kopya yardımcıları

Hazır profiller sabittir. Aşağıdaki yardımcıların her biri profilin değiştirilmiş bir kopyasını
döner:

```swift
let back = DocumentProfile.turkishIDBack
    .settingRequired(false, for: "fatherName")          // bir/birden çok alanı zorunlu ↔ zorunsuz
    .settingMRZRequired(false)                           // MRZ okunsun ama çekimi beklemesin
    // .settingMRZ(MRZRequirement(format: .td1, isRequired: true, level: .parsed))
    // .settingField(FieldDescriptor(key: "issuedBy", isRequired: true))   // alanı değiştir / ekle
    // .removingFields("documentType")                                       // hiç arama
    // .settingKeywordSet(nil)                                               // anahtar kelime kapısını kapat

IdentityScannerView(profile: back) { result in … }
```

`settingMRZRequired(_:)` `format` ve `level`'ı korur ama `issuingState`'i `"TUR"`'a döndürür; MRZ'de
TC kimlik no sağlaması da aranır. Türkiye dışındaki bir kartın profilinde kuralı ülke koduyla
yeniden verin: `.settingMRZ(MRZRequirement(format: .td1, isRequired: false, issuingState: "AZE"))`.

Kopya iki yerde geçerli olur: kendi ekranınızdaki `IdentityScannerView(profile:)` içinde ya da
aynı `id` ile `DocumentProfileRegistry.shared.register(_:)` çağrıldıktan sonra `DocumentScanner`
içinde. SDK'nın hazır kimlik ekranı (`SDKIdCardView`) hazır profili doğrudan kullanır, kopyayı
görmez.

## Alfabe — `ScannerAlphabet`

OCR bir harfi aksanlı bir benzeri olarak okuyabilir ("Ķ", "ŝ", "î"). Alfabe, okunan metni
belgenin harflerine düzeltir: Türkçe kimlikte "Ķ" → "K", "ŝ" → "Ş", "î" → "İ" olur. Azerice
kimlikte "Ə" olduğu gibi kalır, "ə" ve benzerleri "Ə" olur. Varsayılan Türkçedir; ayar
yapmayan uygulamada davranış değişmez.

```swift
ScannerAlphabet.default = .azerbaijani      // tüm tarayıcılar ve SDK'nın kimlik ekranı

var config = ScannerConfiguration.default
config.alphabet = .azerbaijani              // yalnız bu tarayıcı
IdentityScannerView(profile: myProfile, configuration: config) { result in … }
```

Alfabenin alanları:

| Alan | Ne işe yarar | Türkçe |
|---|---|---|
| `extraLetters` | A–Z dışındaki büyük harfler | `ÇĞİÖŞÜ` |
| `locale` | Büyük harf kuralı (i → İ, ı → I) | `tr_TR` |
| `recognitionLanguages` | Vision tanıma dilleri | `tr-TR`, `en-US` |
| `substitutions` | Alfabe dışı okunan harfin karşılığı | `ŝ → Ş`, `î → İ`, `ø → Ö` … |
| `mrzTransliteration` | Harfin MRZ'deki karşılığı (arka yüz karşılaştırması) | `Ş → S`, `İ → I` … |

Tabloda olmayan alfabe dışı bir büyük harfin aksanı düşürülür; kalan harf alfabedeyse o
kullanılır. Küçük harfler yalnız tabloyla çevrilir, çünkü tarayıcı etiket satırlarını
("Soyadı") küçük harflerinden tanır.

Vision Azerice okumaz; `.azerbaijani` tanımayı Türkçe ile yapar, Ə dışındaki harfler ortaktır.
Başka bir dil için hazır alfabeden türetebilir ya da baştan kurabilirsiniz:

```swift
var alphabet = ScannerAlphabet.turkish
alphabet.substitutions["Ț"] = "T"

let custom = ScannerAlphabet(id: "xx", extraLetters: "…", localeIdentifier: "xx",
                             recognitionLanguages: ["en-US"])
```

Hazır kimlik profillerinin alan desenleri Türkçe harflerle yazılıdır. Başka bir dilin kimliği
için kendi profilinizi kurarken desende `letterClass` kullanın:

```swift
pattern: "[\(ScannerAlphabet.azerbaijani.letterClass)]{2,}"   // [A-ZÇƏĞİÖŞÜ]{2,}
```

## Başka ülkenin kimlik kartı: `SDKIdCardFormat`

Kimlik modülü varsayılan olarak TC kimlik kartını tarar. Başka bir ülkenin kartı için iki yüzün
profilini ve alfabeyi tek bir formatta verin. Format `setupSDK`'dan önce atanır; SDK'nın hazır
kimlik ekranı da kendi yazdığınız ekran da onu kullanır.

```swift
let letters = ScannerAlphabet.azerbaijani.letterClass          // A-ZÇƏĞİÖŞÜ
let name = "[\(letters)]{2,}(?:\\s+[\(letters)]{2,})*"
let date = #"\d{2}[.\/\-]\d{2}[.\/\-]\d{4}"#

let front = DocumentProfile(
    id: "az.id.front",
    displayName: "AZ kimlik ön yüz",
    strategy: .visionText,
    fields: [
        FieldDescriptor(key: SDKIdCardFormat.Key.surname, pattern: name, isRequired: true,
                        regionOfInterest: FieldRegion(x: 0.35, y: 0.30, width: 0.40, height: 0.10),
                        labelAnchor: LabelAnchor(variants: ["SURNAME"], direction: .below)),
        FieldDescriptor(key: SDKIdCardFormat.Key.givenNames, pattern: name, isRequired: true,
                        labelAnchor: LabelAnchor(variants: ["GIVEN NAME"], direction: .below)),
        FieldDescriptor(key: SDKIdCardFormat.Key.birthDate, pattern: date, valueType: .date, isRequired: true,
                        labelAnchor: LabelAnchor(variants: ["DATE OF BIRTH"], direction: .below)),
        FieldDescriptor(key: SDKIdCardFormat.Key.documentNumber, pattern: "[A-Z]{2}[0-9]{7}", isRequired: true),
    ],
    keywordSet: DocumentKeywordSet(keywords: [DocumentKeyword(variants: ["IDENTITY CARD"])])
)

let back = DocumentProfile(
    id: "az.id.back",
    displayName: "AZ kimlik arka yüz",
    strategy: .visionText,
    mrz: MRZRequirement(format: .td1, isRequired: true, issuingState: "AZE")
)

IdentifyManager.shared.idCardFormat = SDKIdCardFormat(id: "az.id", front: front, back: back,
                                                      alphabet: .azerbaijani)
```

Örnekteki bölgeler, etiketler ve desenler yer tutucudur; kendi kartınızdan ölçün. Bölgeleri
kart görüntüsünün üzerinde görmek için `RoiPreviewView(profile:image:)` kullanın. Profil yazımı için
bkz. [Kendi Profiliniz](#kendi-profiliniz).

Format verildiğinde:

- Tarayıcı sizin profillerinizle ve alfabenizle çalışır. Otomatik çekim `isRequired` alanları
  ve zorunluysa MRZ'yi bekler.
- Çekimden sonra TC kimlik kartına özel okuma ve denetimler (TC kimlik no sağlaması, anne/baba
  adı) çalışmaz. Profilin okuduğu alanlar aşağıdaki anahtarlarla sunucuya giden modele yazılır.
- `isRequired` bir alan okunamadıysa ya da bir doğrulayıcı tutmadıysa çekim yüklenmez, kullanıcı
  aynı yüzü yeniden çeker. Elle çekimde de böyledir.
- `IdentityScanner.setup()` çağrıldıysa `MRZValidator` her çekimde koşar. Bir yüzde `surname`,
  `givenNames`, `documentNumber`, `birthDate` ya da `expirationDate` okunmadıysa o yüz yüklenmez.
  Yukarıdaki örneğin ön yüzünde `expirationDate` alanı yok; `setup()` çağırıyorsanız ekleyin.
- Arka yüzde ön yüzle karşılaştırılan MRZ alanları: belge no, doğum tarihi, geçerlilik tarihi,
  soyad, ad. Tarihler ön yüzde `gg.aa.yyyy` okunduysa karşılaştırılır.
- Pasaport ve "diğer" belge formattan etkilenmez.

`setupSDK`'da `idCardLang` değerini `.TR` bırakmayın (`.AZ` ya da `.OTHER` verin). `.TR` iken NFC
her başladığında arka yüz MRZ'sindeki belge numarası TC kimlik kartı biçimine göre denetlenir;
uymazsa yerine ön yüzde okunan seri no kullanılır. NFC bilgi düzeltme ekranı dilden bağımsız
olarak kimlikte 1 harf ve 8 harf/rakam ister (ör. A32R17869).

Sunucuya giden alanlar (`SDKIdCardFormat.Key`):

| Anahtar | Ön yüz | Arka yüz |
|---|---|---|
| `personalNumber` | `idTcknOcr` | `idTcknMRZ` (yoksa MRZ'nin isteğe bağlı verisi) |
| `surname` | `idSurnameOcr` | `idSurnameMRZ` |
| `givenNames` | `idNameOcr` | `idNameMRZ` |
| `birthDate` | `idBirthDateOcr` | `idBirthDateMRZ` |
| `documentNumber` | `idSerialNoOcr` | `idDocumentNumberMRZ` |
| `expirationDate` | `idValidUntilOcr` | `idValidDateMRZ` |
| `nationality` | `idNationalityOcr` | `idNationalityMRZ` |
| `sex` | `idGenderOcr` | `idGenderMRZ` |
| `motherName`, `fatherName`, `issuedBy` | yok | `idMotherNameOcr`, `idFatherNameOcr`, `idIssuedByOcr` |

Başka adla tanımladığınız alan `RecognizedDocument.fields` içinde size döner, sunucuya gitmez.
Kişisel numara için `tckn` anahtarını kullanmayın: o anahtar TC kimlik no sağlamasından geçer.
Kendi numara kuralınızı [doğrulayıcı](#doğrulayıcılar) olarak ekleyin.

Arka yüzde MRZ kuralı varsa ve kontrol haneleri tutuyorsa MRZ'nin değerleri belgeye yazılır ve
aynı anahtardaki basılı alanın yerini alır: `documentNumber`, `birthDate` ve `expirationDate`
(YYAAGG), `surname`, `givenNames`, `sex`, `nationality`, `documentType`, `optionalData`,
`optionalData2`, `mrzText`. NFC anahtarı bu değerlerden kurulur, bu yüzden çipli kartta MRZ'yi
zorunlu tutun.

Kendi ekranınızda tarayıcının sonucunu olduğu gibi ViewModel'e verin:

```swift
IdentityScannerView(profile: IdentifyManager.shared.idCardFormat?.front ?? .turkishIDFront) { result in
    if case .success(let document) = result { viewModel.scanFront(document: document) }
}
```

`scanFront(image:)` ve `scanBack(image:)` yalnız görüntü alır, profilin okuduğu alanları
taşımaz; özel formatta `document:` olanları kullanın.

Sınırlar:

- MRZ yalnız TD1 (3×30) kimlik kartında desteklenir. Belge numarası 9 karakteri aşan kartlar
  okunmaz.
- Vision'ın okumadığı dillerde tanıma en yakın dille yapılır (bkz. [Alfabe](#alfabe--scanneralphabet)).
- Hologramlı kimlik (OVD) modülü formatı kullanmaz, TC kimlik kartını tarar.
- Sunucunun TC kimlik no dışındaki bir kişisel numarayı nasıl karşıladığı panel ayarınıza
  bağlıdır; canlıya çıkmadan önce test ortamında deneyin.

## Doğrulayıcılar

Kayıtlı doğrulayıcılar sonuçlarını `validationResults`'a yazar. `doc.isValid` bunların özetidir.

- `TCKNValidator`: TC kimlik numarasının checksum kontrolü
- `MRZValidator`: MRZ satırlarının check-digit kontrolü. Profile bakmadan her belgede
  `surname`, `givenNames`, `documentNumber`, `birthDate` ve `expirationDate` alanlarını da arar;
  biri yoksa `isValid` `false` olur (ör. `.generic`, `.bankCard`, `.a4Document`).

Kendi kuralınız için `DocumentValidator` protokolünü uygulayın:

```swift
struct AgeValidator: DocumentValidator {
    let key = "birthDate"
    func validate(_ document: inout RecognizedDocument) -> [ValidationResult] {
        // doc.fields["birthDate"] üzerinden 18+ kontrolü...
    }
}
Task { await DocumentValidatorRegistry.shared.register(AgeValidator()) }
```

Her doğrulayıcının `key`'i farklı olmalı. Aynı `key` ile yapılan kayıt öncekinin yerine geçer;
hazır doğrulayıcılar `"tckn"` ve `"mrz"` adını kullanır. Doğrulayıcıların koşma sırası ve
`validationResults`'taki sıra belirsizdir, sonuçları `field` adıyla okuyun.

---

## Sonuç Modeli — `RecognizedDocument`

| Alan | Anlam |
|---|---|
| `croppedImage` | Belge görseli. Kart köşeleri bulunduysa kenarlardan kırpılır ve perspektifi düzeltilir, bulunmadıysa kılavuz çerçeveden kırpılır |
| `fields` | Alan sözlüğü (`FieldDescriptor.key` → `DocumentField`) |
| `rawText` | Belgeden okunan tüm ham metin |
| `validationResults` | Alan bazlı doğrulama sonuçları |
| `isValid` | Kayıtlı doğrulayıcıların bütün sonuçları geçti mi. Doğrulayıcılar profile bakmaz; `MRZValidator` ad, soyad, belge numarası ve tarih alanları olmayan belgeyi geçersiz sayar |
| `profileID` | Sonucu üreten profil |

## Görünüm ve Davranış Ayarları

`IdentityScannerView`'ın bütün init parametreleri:

| Parametre | Ne işe yarar |
|---|---|
| `profile` | Hangi belgenin nasıl taranacağı (yukarıya bakın) |
| `style: QuadrilateralStyle` | Dörtgen overlay'in görünümü (köşe stili, renkler) |
| `configuration: ScannerConfiguration` | HUD metinleri, zamanlama ve çerçeve modu (aşağıda) |
| `frameMode: ScannerFrameMode?` | Çerçeve modunu yalnızca bu çağrı için değiştirir (`nil` ise configuration'daki kullanılır) |
| `debugROI` | Alan bölgelerini ekranda çizer (geliştirme için) |
| `externalTorchOn` | El fenerini dışarıdan kontrol etmek için (`Binding<Bool>`) |
| `onTorchAvailability` | Cihazda fener olup olmadığını bildirir |
| `speechKey` / `speechModule` | Açılışta sesli yönerge ([ReadAloud](../../IdentifySample/Modules/ReadAloud.md) sistemiyle) |
| `dismissesOnResult` | Sonuçtan sonra ortamın `dismiss`'i çağrılsın mı (varsayılan `true`). Tarayıcıyı bir ekranın parçası olarak gömüyorsanız `false` verin, yoksa ekranın kendisi kapanır |
| `keepsCameraRunning` | Başarılı çekimden sonra kamera açık kalsın mı (varsayılan `false`). `true` verirseniz yalnızca kare işleme durur, önizleme canlı kalır |
| `scanSession` | Değeri değişince tarayıcı kamerayı yeniden kurmadan güncel `profile`/`configuration` ile yeni çekime hazırlanır (ön yüzden arka yüze geçerken). `keepsCameraRunning` ile birlikte anlamlıdır |
| `pausesDetection` | `true` iken kamera açık kalır ama tarayıcı algılamaz ve çekmez (ör. yükleme sürerken); `false` olunca algılama sıfırdan başlar. Algılamayı `stabilityConfirmFrames`'i büyüterek durdurmayın: TC kimlikte hızlı çekim kapanır |
| `onResult` | `Result<RecognizedDocument, Error>` |

TC kimlikte hızlı çekim kararı `frameMode:` parametresine değil `configuration.frameMode`'a bakar;
çerçeveyi değiştirecekseniz `configuration` içinde verin
([Hızlı çekim ve çerçeve](#hızlı-çekim-ve-çerçeve)).

Yönerge satırını `showsGuidance` ile gizleyebilirsiniz. 3.3.0'dan itibaren yerini
`guidancePosition` ile seçersiniz: alt, çerçevenin içi ya da çerçevenin hemen üstü
([Yönerge satırının yeri](#yönerge-satırının-yeri-330)). Satırın yazı tipi temayı izler; boyutu ve
rengi değişmez. "Manuel Çek" düğmesini `automation.manualCaptureFallback = false` kapatır
([Otomatik Davranışlar](#otomatik-davranışlar--scannerautomation)). Tarayıcıda iptal düğmesi
yoktur; sunumu siz kapatırsanız `onResult` çağrılmaz.
Çerçevenin içine host içeriği (ör. kart çizimi) koyamazsınız. Fener, kapat düğmesi ya da adım
göstergesi gibi öğeleri tarayıcının üstüne `ZStack` ile kendiniz çizebilirsiniz.

Tarayıcı varsayılan olarak sonucu teslim edince kendini `dismiss()` eder, bu yüzden onu
`fullScreenCover` ya da `sheet` içinde sunun. En kısa yol `.documentScanner(isPresented:…)`
modifier'ıdır: sunumu ve kapanışı kendisi yapar, üstüne katman koymak için `navOverlay`
kullanırsınız. Tarayıcıyı bir ekranın gövdesine gömecekseniz `dismissesOnResult: false` verin. Ön
ve arka yüzü aynı kamera oturumunda çekmek için `keepsCameraRunning: true` verip her yüzde
`scanSession`'ı artırın. Çalışan örnek:
[IdCardSingleScreenCustomView.swift](../../IdentifySample/Modules/IdCard/IdCardSingleScreenCustomView.swift).

### HUD Metinleri ve Zamanlama — `ScannerConfiguration`

Tarayıcının bütün yönerge metinleri (`idle`, `focusing`, `reading`, `locked`, `tooClose`,
`tooFar`, `centreDocument`, `align`, `glare`, `manualCapture`...) aktif SDK diline
göre hazır gelir ve her biri tek tek değiştirilebilir. `ScannerGuidanceTexts` init'inde `cancel`
ve `manualCaptureTitle` da zorunludur, ama hiçbir ekran bu ikisini göstermez. `glare` metnini boş verirseniz yalnızca
metin kaybolur, parlama kontrolü çalışmaya devam eder (kontrolü kapatmak için
[Otomatik Davranışlar](#otomatik-davranışlar--scannerautomation) bölümüne bakın).

Dört hazır kompozisyon var ve her birinin global override kancası bulunuyor:

```swift
ScannerConfiguration.default    // kimlik ön yüz   (override: .overrideDefault)
ScannerConfiguration.idBack     // kimlik arka yüz (override: .overrideIDBack)
ScannerConfiguration.passport   // pasaport        (override: .overridePassport)
ScannerConfiguration.document   // serbest belge   (override: .overrideDocument)

// Örnek: kimlikte bekleme metnini değiştir (ön ve arka yüz)
SDKLocalization.shared.setOverride(key: .scannerIdleId, language: .tr,
                                   value: "Kimliğinizi çerçeveye yerleştirin")
```

Override kancası yapılandırmayı verildiği haliyle dondurur. `overrideDefault` yalnız ön yüzü
değiştirir; metni dil değişince güncellenmez, sonradan yapılan `ScannerTimingConfig.default` ayarı
da uygulanmaz. Yalnız metni değiştirmek için `SDKLocalization` kullanın.

Çekim hızı, odak davranışı ve elle çekim düğmesinin gecikmesi `timing` altında ayarlanır
(`ScannerTimingConfig`).
TC kimlikte `sweepPassDuration`'ı değiştirmek (kısaltmak da), `capturesPhotoAtSweepStart`'ı açmak ya
da `stabilityConfirmFrames`'i 4'ün üstüne çıkarmak hızlı çekimi kapatır
([Hızlı çekim ve çerçeve](#hızlı-çekim-ve-çerçeve)).

Duruma bağlı dokuz metin daha vardır. Boş bırakılan gösterilmez:

| Metin | Ne zaman | Kimlik için varsayılan |
|---|---|---|
| `preparing` | Kamera ilk karesini verene kadar. | Hazırlanıyor... |
| `start` | Belge bu taramada tanınana kadar; tanındıktan sonra yerini `idle` alır. Anahtar kelimesi olmayan profillerde (pasaport, serbest belge) belge "tanınmaz", metin kalır. | SDK'nın kimlik ekranında "Belgenin Ön Yüzünü Hizalayın" / "Belgenin Arka Yüzünü Hizalayın"; `IdentityScannerView` doğrudan kullanılıyorsa boş |
| `notDetected` | Çerçeveye oturan nesnede belgenin anahtar kelimeleri `timing.notDetectedDelay` (varsayılan `4.0` sn) boyunca bulunamazsa: başka bir kart ya da yanlış yüz. | Kimlik tespit edilemedi. Lütfen geçerli bir kimlik kartı kullanın. |
| `orientation` | Sabit çerçevede belge dik tutulursa. Pasaportta gösterilmez. | Kimliği yatay tutun |
| `upsideDown` | Sabit çerçevede belge baş aşağı tutulursa. Kare 180° çevrilip anahtar kelimeler yeniden aranır; iki yüzde de çalışır. Pasaportta gösterilmez. | Kimlik ters duruyor, düzeltin |
| `tilted` | Sabit çerçevede belge 12° ve üstü eğik tutulursa. Pasaportta gösterilmez. | Kimlik eğik duruyor, düzeltin |
| `unreadable` | Kart çerçeveye oturmuş, net ve sabitken zorunlu bir alan ya da zorunlu MRZ 2 saniye boyunca okunamazsa. Profilde zorunlu alan yoksa gösterilmez. Duruş, mesafe, parlama ve odak uyarılarından sonra gelir. | Kimlik bilgileri okunamıyor |
| `turnToFront` | Ön yüz taranırken kartın arka yüzü çerçevede kalırsa. Yalnız hızlı çekimde. | Kartın arka yüzü görünüyor. Lütfen kartı çevirip ön yüzünü gösterin. |
| `turnToBack` | Arka yüz taranırken ön yüz çerçevede kalırsa. Yalnız hızlı çekimde. | Kartın ön yüzü görünüyor. Lütfen kartı çevirip arka yüzünü gösterin. |

`orientation`, `upsideDown` ve `tilted` duruş uyarısıdır ve yaklaştır/uzaklaştır uyarısından önce gelir.

#### Yönerge satırının yeri (3.3.0)

Yönerge satırı varsayılan olarak ekranın altındadır. Yeri `guidancePosition` ile değişir:

```swift
ScannerConfiguration.guidancePositionDefault = .aboveFrame   // bütün profiller için

var cfg = ScannerConfiguration.default
cfg.guidancePosition = .insideFrame                          // yalnız bu yapılandırma için
```

| Değer | Yer |
|---|---|
| `.bottom` | Ekranın altı (varsayılan) |
| `.insideFrame` | Belge çerçevesinin ortası, yarı saydam zeminle; kart görünür kalır |
| `.aboveFrame` | Belge çerçevesinin hemen üstü |

Çerçeve konumları sabit çerçeveyle (`.fixedFrame`) çalışır. `.dynamicQuad` modunda izlenecek
çerçeve olmadığı için satır altta kalır.

#### Anne ve baba adı okuması (3.3.0)

TC kimliğin arka yüzünde anne ve baba adı varsayılan olarak okunur. Kapatmak için kimlik kamerası
açılmadan önce:

```swift
SDKOcrConfig.shared.readsParentNames = false
```

Kapalıyken arka yüz taraması bu iki adı beklemez ve okumaz. Adlar sunucuya boş gider
(`idMotherNameOcr`, `idFatherNameOcr`), kart bunlar eksik diye reddedilmez. MRZ, ön yüz ve veren
makam eskisi gibi okunur. Ayar SDK'nın kimlik ekranında ve TC kimlik arka yüz profiliyle
kullanılan `IdentityScannerView`'da geçerlidir.

#### Yönergelerin seslendirilmesi

Ekrandaki yönerge her değiştiğinde sesli okunur (`ScannerAutomation.guidanceSpeech`,
varsayılan açık). Süren okuma bölünmez; arada birkaç yönerge değişirse yalnız sonuncusu
okunur. Kamera ilk karesini vermeden hiçbir şey okunmaz, bu yüzden `preparing` sessizdir.

Durum bildiren iki metin ekranda görünür ama yalnız karşılığı varken okunur: `reading`
("Kimlik okunuyor…") çekim başladığında, `focusing` ("Odaklanıyor…") kart yerine oturmuş,
alanları okunmuş ve çekimi bekleten tek şey odakken. Aynı cümle 5 saniye içinde ikinci kez
okunmaz. Tutmayan çekimden sonra ekrana dönen `idle` metni de okunmaz.

Ses, modülün sesli okuma modunu izler: `SDKSpeechConfig` o modül için `.off` ise yönergeler de
sessizdir. Okunan metin ekrandaki metindir. Sesin farklı bir cümle okuması için anahtarın
sonuna `Tts` ekleyip o metni de kaydedin:

```swift
// Tek bir yönergeyi değiştir (ekranda ve seste)
SDKLocalization.shared.setOverride(key: .scannerTooFarId, language: .tr,
                                   value: "Kimliği kameraya yaklaştırın")

// Ekranda kısa metin, seste tam cümle
SDKLocalization.shared.registerOverrides([.tr: [
    "ScannerTooCloseId":    "Uzaklaşın",
    "ScannerTooCloseIdTts": "Kimliğinizi uzaklaştırın",
]])

// Kendi ses kaydınız: anahtarla aynı adlı klibi bundle'a koyun (ScannerTooFarId.m4a)
SDKSpeechConfig.shared.setMode(.customAudio, for: .idCard)

// Yönergeleri seslendirme, yalnız baştaki talimat okunsun
ScannerAutomation.default.guidanceSpeech = false
```

Dile özel kayıt için dosya adına dil kodu eklenir (`ScannerTooFarId_tr.m4a`). Klip yalnız
SDK'nın hazır metinleri için aranır. `ScannerGuidanceTexts`'e elle yazdığınız metnin anahtarı
yoktur; o metin sistem sesiyle okunur, `fallbackToNativeIfAudioMissing` kapalıysa okunmaz.
`Tts` ekli ayrı ses metni de yalnız hazır metinlerde çalışır.

### Çerçeve Modu — `ScannerFrameMode`

Tarayıcı belgenin karedeki yerini iki yoldan biriyle bulur:

| Mod | Nasıl çalışır |
|---|---|
| `.fixedFrame(ScannerFixedFrame)` | Ekrana sabit bir çerçeve çizilir, kullanıcı belgeyi ona hizalar. OCR yalnızca çerçevenin içini okur. Kimlik ve pasaportta varsayılan budur. |
| `.dynamicQuad` | Belge canlı dikdörtgen tespitiyle takip edilir ve perspektifi düzeltilir. Serbest belgede varsayılan budur. |

Mod her belge türü için ayrı seçilir. `ScannerConfiguration` presetleri de zaten türe göre ayrıdır:

```swift
// Varsayılanlar: kimlik ve pasaport sabit çerçeve, serbest belge takip modu
ScannerFrameMode.idCardDefault   = .fixedFrame(.idCard)     // kimlik
ScannerFrameMode.passportDefault = .fixedFrame(.passport)   // pasaport
ScannerFrameMode.documentDefault = .dynamicQuad             // serbest belge

// Takip moduna dönmek: tek satır
// (TC kimlikte hızlı çekimi de kapatır)
ScannerFrameMode.idCardDefault = .dynamicQuad

// Çerçevenin ölçüsü de ayarlanabilir — ölçüler EKRAN NOKTASI cinsinden
ScannerFrameMode.idCardDefault = .fixedFrame(
    ScannerFixedFrame(aspect: 1.585,          // belgenin en/boy oranı
                      horizontalPadding: 15,  // iki yandan boşluk (pt)
                      verticalOffset: -24,    // merkezden kaydırma (pt, negatif = yukarı)
                      cornerRadius: 16)       // köşe yarıçapı (pt)
)
```

Hazır geometriler `.idCard` (ID-1, 1.585), `.passport` (TD3 veri sayfası, 1.42) ve `.document`
(A4 dikey, 0.707). Üçünde de 15pt yan boşluk, 16pt köşe yarıçapı ve `maxWidth: 630` var.

`maxWidth` çerçevenin nokta cinsinden en fazla ne kadar genişleyeceğini belirler. Telefonda bu
sınıra hiç ulaşılmaz, tablette ise belirleyici olur. Yalnızca yan boşluk kuralıyla iPad'de
yaklaşık 790 pt'lik bir çerçeve çizilirdi ve kullanıcının 85 mm'lik kartı lensin yakın odak
sınırından daha yakına getirmesi gerekirdi. Belge çerçeveyi hiç dolduramaz, otomatik çekim de
tetiklenmezdi. Değeri düşürmenin de bir bedeli var: kırpılıp gönderilen bölge çerçevedir, onu
yarıya indirirseniz OCR'a giden piksel sayısı dörtte bire düşer.
TC kimlikte `maxWidth`'i 630'un, `maxHeightFraction`'ı 0.72'nin üstüne çıkarmak, telefonda çerçeveyi
değiştirmese de hızlı çekimi kapatır.

> Çerçeve önce ekran noktasında ölçülür, sonra kamera koordinatına çevrilir. Kamera tamponuna göre
> ölçmek daha sezgisel görünse de yanlış sonuç verir. Önizleme ekranı doldurmak için tamponu
> kırpar; bu yüzden tampon genişliğinin %90'ı görünen genişliğin %90'ı etmez. Çerçeve ekrandan
> taşar ve kırpılan bölge belgeden çok daha geniş kalır. Ekranda ölçünce gördüğünüz çerçeve ile
> kırpılan bölge birebir aynı olur.

Sabit modda lens ve kamera geçişi kapalıdır. Geçişin tek amacı kaybolan tespiti kurtarmaktı. Sabit
çerçevede kurtarılacak bir tespit yok, ama geçiş kadrajı yine kaydırırdı. Otomatik çekim iki modda
da aynı işler: alanlar eşleşince tarama çizgisi başlar ve iki aday görüntüden en keskini teslim
edilir.
TC kimlikteki hızlı çekim ise yalnız sabit çerçevede açılır
([Hızlı çekim ve çerçeve](#hızlı-çekim-ve-çerçeve)).

Teslim edilen görüntü çerçeveye göre değil, belgeye göre kırpılır. Sabit çerçeve kullanıcıyı
yönlendirir ve OCR bölgesini belirler. Çekim anında çerçevenin içinde belgenin gerçek kenarları
aranır ve kırpma bunlara göre yapılır; dinamik modda da davranış aynıdır. Kenarlar bulunamazsa ya
da bulunan şekil belgeye benzemezse çerçeve kırpması teslim edilir. Yani bu deneme sonucu hiçbir
durumda kötüleştirmez.

#### Hızlı çekim ve çerçeve

TC kimlik kartının ön ve arka yüzünde (`.turkishIDFront`, `.turkishIDBack` ve
[kopyaları](#hazır-profili-değiştirmek--kopya-yardımcıları)) zorunlu alanlar canlı karelerde
kilitlenince tarayıcı daha az kare bekler, fotoğrafı tarama animasyonunun başında çeker ve
animasyonu kısaltır. Bu hızlı çekim varsayılan olarak açıktır: SDK'nın kimlik ekranında
3.2.1'den, kendi kimlik ekranınızda ya da KYC dışında kullandığınız `IdentityScannerView`'da
(`.documentScanner` dahil) 3.3.0'dan itibaren. Pasaportta, eski tip belgede (`.oldSchool`),
`idCardFormat` ile verilen kartta ve `idCardLang` `.TR` değilken açılmaz; bu belgeler aşağıdaki
ayardan bağımsız olarak önceki akışla çekilip okunur.

Hızlı çekimi kapatıp önceki akışa dönmek için kimlik taraması başlamadan, ör. uygulama açılışında:

```swift
// 3.3.0+, varsayılan true. SDK'nın kimlik ekranı dahil bütün TC kimlik taramaları için
ScannerConfiguration.fastIdCaptureEnabled = false
```

Bu ayarla TC kimlik, SDK'nın kimlik ekranı dahil hızlı çekimden önceki akışla çekilir (SDK'nın
kimlik ekranındaki MRZ karşılaştırması 3.2.1'deki gibi sürer). 3.2.1'de bu ayar yoktur; orada
hızlı çekim yalnız SDK'nın kimlik ekranında açılır.

Ayar açıkken kendi ekranınızda iki şey daha SDK'nın kimlik ekranındaki gibi çalışır. Aşağıdaki
tablodaki ayarlar bunları kapatmaz, yalnız bu ayar kapatır:

- `expectedMRZValues` vermediyseniz arka yüzün MRZ'si ön yüzde okunanlarla karşılaştırılır;
  uyuşmazsa otomatik çekim olmaz
  ([MRZ karşılaştırması](#neyin-çekimi-beklettiğine-profil-karar-verir)). Ön ve arka yüzü tek
  tarayıcıda çekiyorsanız (`keepsCameraRunning` + `scanSession`) bu değerler `scanSession`
  değiştiği anda alınır; `scanSession`'ı ön yüz yüklendikten sonra (`vm.currentSide == .back`
  olunca) artırın.
- Sonucun görüntüsünü (`croppedImage`) değiştirmeden `vm.scanFront(image:)` / `scanBack(image:)`'a
  ya da `IdentifyManager.shared.startFrontIdOcr` / `startBackIdOcr`'a verirseniz okuma, SDK'nın
  kimlik ekranındaki gibi canlı karelerin okumalarıyla birlikte yapılır. Kopyalanan, küçültülen ya
  da döndürülen görüntü eskisi gibi okunur.

Çerçevenin görünümünü ve konumunu değiştirmek hızlı çekimi kapatmaz: `QuadrilateralStyle` (çizgi,
renk, köşe stili, karartma), `cornerRadius`, `horizontalPadding`, `verticalOffset`,
`captureFitTolerance`, `overflowTolerance`. Tarayıcıya verdiğiniz yapılandırmada şunlar hızlı
çekimi kapatır; global varsayılanlarla verilince (`ScannerFrameMode.idCardDefault`,
`ScannerTimingConfig.default` / `.idBack`, `ScannerAutomation.default`,
`ScannerConfiguration.showsSweepLineDefault` ve `.overrideDefault` / `.overrideIDBack`) SDK'nın
kimlik ekranında da:

| Ayar | Kapatan değer |
|---|---|
| `frameMode` | `.dynamicQuad` (takip modu). `ScannerConfiguration(texts:timing:)` ile kurulan yapılandırmada `frameMode` verilmezse bu olur |
| `ScannerFixedFrame.aspect` | Yaklaşık 1.46–1.71 dışı (kart oranı 1.585 ± %8) |
| `ScannerFixedFrame.maxWidth` / `maxHeightFraction` | 630'dan / 0.72'den büyük; telefonda çerçeve değişmese de |
| `timing.stabilityConfirmFrames` (onay serisi) | 4'ten büyük; küçültmek kapatmaz |
| `timing.sweepPassDuration` / `timing.capturesPhotoAtSweepStart` | `0.5` dışında (kısaltmak da) / `true` |
| `automation.fieldLocking` / `showsSweepLine` | `false` |

Hızlı çekim tarama süresini ve fotoğraf anını kendisi seçtiği için `sweepPassDuration`'a ya da
`capturesPhotoAtSweepStart`'a dokunan tarama önceki akışta kalır. Yükleme sürerken algılamayı
durdurmak için onay serisini büyütmeyin (ör. `stabilityConfirmFrames = .max`),
`pausesDetection: true` verin.

Hızlı çekim kararı yapılandırmadaki `frameMode`'a bakar. `IdentityScannerView(frameMode:)`
parametresi çizimi ve taramayı değiştirir ama karara girmez: takip modunu parametreyle verirseniz
hızlı çekim açık kalır, sabit çerçeveyi parametreyle verip yapılandırmada takip modu bırakırsanız
açılmaz. Çerçeveyi yapılandırmada verin:

```swift
// Hazır geometriden türetin: oran, boyut sınırı ve documentWidthMM (odak yakınlaştırması) korunur
var frame = ScannerFixedFrame.idCard
frame.verticalOffset = -60   // konum serbest
var config = ScannerConfiguration.default
config.frameMode = .fixedFrame(frame)
IdentityScannerView(profile: .turkishIDFront, configuration: config) { result in … }
```

Kendi ekranınızda hızlı çekimin açık olup olmadığı ve kapatan neden SDK loguna yazılır.

### Mesafe kapısı — "çerçeveye oturmadan çekmez"

Sabit modda belge çerçeveye oturana kadar çekim yapılmaz. Bu sırada HUD kullanıcıya ne yapması
gerektiğini söyler:

| Durum | Yönerge |
|---|---|
| Belge çerçeveden taşıyor | "Kimliği biraz uzaklaştırın" |
| Belge çerçevenin epey içinde kalıyor (uzaktan çekim) | "Kimliği biraz yaklaştırın" |
| Boyut doğru ama bir yana kaymış | "Kimliği çerçeveye ortalayın" |
| Netlik gelmiyor ve lens yakın sınırda | "Kimliği biraz uzaklaştırın" (belge asgari odak mesafesinden daha yakında) |
| Belgede parlama var | `texts.glare`. Patlamış piksel oranı eşiği aşınca çekim bekletilir |

Belge oturduktan sonra da çekim hemen yapılmaz, görüntünün sabitlenmesi beklenir. Ardışık kareler
arasındaki fark (kamera ya da belge hareketi) ve cihazın IMU'su birlikte sakin görünmeli, sonra
0.5 sn daha beklenir. Amaç kullanıcıyı kıpırdamaz hale getirmek değil, bulanık kare yüklenmesini
önlemektir. Mesafe kararında histerezis var; belge bir kez oturduktan sonra yönerge sınırda
"yaklaştırın" ile "uzaklaştırın" arasında gidip gelmez.
TC kimlikte hızlı çekim açıkken zorunlu alanlar canlıda kilitlendiyse iki net ve sabit kare (çok
net ve sabitte bir) ve 0.1 sn bekleme yeter ([Hızlı çekim ve çerçeve](#hızlı-çekim-ve-çerçeve)).

Ölçüyü `ScannerFixedFrame` ile ayarlarsınız:

```swift
ScannerFixedFrame(aspect: 1.585,
                  captureFitTolerance: 30,   // pt — kenar başına izin verilen boşluk
                  overflowTolerance: 4)      // pt — çerçeveyi taşma payı
```

`captureFitTolerance` varsayılan olarak 30pt'dir. 360pt genişliğindeki bir çerçevede bu, belgenin
çerçevenin en az %83 kadarını doldurması demektir. 10'a indirirseniz neredeyse tam oturma istenir,
yükseltirseniz kural gevşer.

Boyut ve konum ayrı ölçülür. Boyut için karşılıklı kenarlardaki toplam boşluğa bakılır; belgenin
nerede durduğu bu değeri değiştirmez. Kaymışlık için bu boşluğun iki yana ne kadar dengesiz
dağıldığına bakılır. İkisi ayrı ölçülmeseydi doğru boyutta ama sola kaymış bir kimlik için
"yaklaştırın" denirdi.

> Kapı yalnızca elinde kanıt varken çekimi kısıtlar. Belgenin kenarları bulunamıyorsa (koyu kart
> ve koyu zemin, düşük ışık) karar üretilmez ve çekim eskisi gibi serbest kalır. Öyle olmasaydı
> tarayıcı hiç tetiklenmeyen bir ekrana dönüşebilirdi. Elle çekim düğmesi her durumda bu kapının
> dışındadır.

Bütün profiller belgenin kenarlarını bulmayı dener, ama başarı oranı profile göre değişir; çünkü
dikdörtgen tespitinin en-boy ve güven eşikleri profile özeldir. En çok kimlik ve ehliyet kazanır:
alan ROI'leri karta göre tanımlandığından kırpmadaki kayma bölgesel OCR'ı da kaydırır. Tanınmayan
belge profili en katı eşiklere sahip olduğu için en sık çerçeve kırpmasına düşer.

### Otomatik Davranışlar — `ScannerAutomation`

Tarayıcının kullanıcıdan bir şey beklemeden yaptığı işler bunlar. `autoTorch` varsayılan olarak
kapalı, diğerleri açık. Değiştirmek için:

```swift
// Tüm tarayıcılar için (kimlik, pasaport, belge) — tarayıcı açılmadan önce
ScannerAutomation.default.autoTorch = true

// Yalnız bir tarayıcı için
var cfg = ScannerConfiguration.default
cfg.automation.manualCaptureFallback = false
IdentityScannerView(profile: .turkishIDFront, configuration: cfg) { … }
```

| Anahtar | Açıkken ne yapar | Kapatınca |
|---|---|---|
| `autoTorch` (varsayılan kapalı) | Sahne çok karanlıksa ve belge 4 sn boyunca bulunamazsa feneri açar. Kameranın elle kapatılması da karanlık sahne sayılır. 3.3.1'den itibaren taramada bir kez yanar ve kart kadraja girince söner. Kullanıcı feneri kapattıysa yanmaz. | Fener yalnızca kullanıcı ya da host açarsa yanar. |
| `ultraWideLensSwitch` | Belge kadrajı dolduruyor ama geniş lens netleyemiyorsa (belge çok yakın) ultra-geniş lense geçer ve "uzaklaştırın" der. | Geniş lenste kalır; kullanıcının kartı netlik gelene kadar uzaklaştırması gerekir. |
| `wideLensRecovery` | Ultra-geniş lensten geniş lense kendiliğinden döner (senaryolar aşağıda). | Ultra-geniş lense geçildiyse tarama bitene kadar orada kalınır. |
| `manualCaptureFallback` | Otomatik çekim zorlanınca **Elle çek** düğmesini gösterir: `manualCaptureHintDelay` sn geçince ya da `maxAutoCaptureFails` kez başarısız denemeden sonra. | Düğme hiç çıkmaz. Tarayıcı başarılı olana ya da kullanıcı ekrandan çıkana kadar otomatik çekimi dener. |
| `glareGate` | Kartta parlama varken çekimi bekletir ve `texts.glare` metnini gösterir. | Parlama yok sayılır; yansımanın altında kalan alanlar OCR'da okunamayabilir. |
| `exposureBoost` | Loş ışıkta görüntüyü biraz aydınlatır (+0.7 EV). Belge bulunamazsa ya da belge görünüp zorunlu alanlar okunmuyorsa (gölge) 1,5 sn sonra devreye girer. Kullanıcı fark etmez. | Kameranın kendi pozlaması kullanılır. |
| `fieldLocking` | Geçerli okunan alan okunmuş kalır; alanların aynı karede okunması gerekmez. Hepsi kilitlenince OCR durur, çekim yalnızca net ve sabit bir kare bekler. Ayrıntı aşağıda. | Zorunlu alanların hepsi aynı karede, art arda birkaç karede okunmalıdır. Değerler her zaman fotoğraftan gelir. |
| `facePhotoCheck` | Vesikalık canlıda görülüp çekilen fotoğrafta bulunamazsa (üstünde el varsa) çekimi kabul etmez. | Fotoğrafta vesikalık aranmaz. |
| `guidanceSpeech` | Ekrandaki yönerge her değiştiğinde sesli okunur (modülün sesli okuma modu açıksa). | Yalnızca tarama başındaki talimat okunur. |

#### Manuel Çek reddi — `manualCapturePolicy`

Kullanıcı **Manuel Çek**'e bastığında kare yine denetlenir: kart var mı, doğru yüz mü, net mi.
Denetimden geçmeyen kare varsayılan olarak alınmaz, ekranda bir yönerge çıkar ve düğme yeniden
basılabilir. Kullanıcı kartın yanlış yüzünü gösteriyorsa bu, düğme çalışmıyor gibi görünebilir.
`manualCapturePolicy` ile reddedilen basışta ne olacağını siz seçersiniz. Ayar uygulama kodundan
verilir, panelden gelmez.

```swift
// Uygulama açılırken; SDK'nın kimlik ekranı dahil bütün tarayıcılar
ScannerAutomation.default.manualCapturePolicy = ManualCapturePolicy(
    action: .captureAndFail,              // taramayı başarısız bitir, hata mesajını göster
    appliesTo: [.wrongSide],              // yalnız kartın öbür yüzü görünüyorsa
    rejectsBeforeAction: 1,               // ilk yanlış basış yalnız yönerge gösterir
    wrongSideGuidance: .liveAndManualTap  // yönerge "kartı çevirin" der
)

// Yalnız kendi açtığınız bir tarayıcı için
var cfg = ScannerConfiguration.default
cfg.automation.manualCapturePolicy.action = .captureAndValidate
```

##### `action`: reddedilen basışta ne olur

| Değer | Kullanıcı ne görür | Teknik |
|---|---|---|
| `.guide` (varsayılan) | Kare alınmaz, yönerge çıkar, düğme yeniden basılabilir. | Önceki sürümlerin davranışı. 2 retten sonra bulanık kare ve gevşek kesim yine geçer. Zorunlu elle modda anahtar kelimesi okunmayan kare de geçer. |
| `.captureAndValidate` | Kare alınır, kimlik ekranı onu okuyup yükler. Sunucu reddederse olağan "tekrar deneyin" ya da hak bitince hata mesajı çıkar. | Belge `isManualCapture == true` ve `manualCaptureRejection` (ret sebebi) dolu teslim edilir. |
| `.captureAndFail` | Tarama kapanır, sebebin hata mesajı çıkar ("Kartın arka yüzü görünüyor. Lütfen kartı çevirip ön yüzünü gösterin." gibi). "Tamam"dan sonra aynı yüz yeniden taranır. Hiçbir şey yüklenmez. | Tarayıcı `ScanningError.manualCaptureRejected(sebep)` ile biter. Kendi ekranınızda bu hatayı iptalden ayırın. |

##### `appliesTo`: hangi sebeplerde uygulanır

Varsayılan: hepsi. Listede olmayan sebep `.guide` davranışında kalır.

| Sebep | Ne demek | Kimlik ekranındaki hata mesajı (`.captureAndFail`) |
|---|---|---|
| `.cardNotFound` | Karede kart yok. Kartın kenarları ne basılan karede ne de düğmeyi açan karede bulundu. | `ScannerNotDetectedId` |
| `.cardTilted` | Kart var ama çok eğik; temiz kesilemiyor. | `ScannerTiltedId` |
| `.wrongSide` | Kartın öbür yüzü görünüyor (yalnız TC kimlik). Ön yüz taranırken MRZ'nin en az 2 satırı, arka yüz taranırken ön yüzün TC no ve tarih düzeni okundu. | `ScannerTurnToFrontId` / `ScannerTurnToBackId` |
| `.wrongDocument` | Bir şey var ama beklenen belge değil; belgenin anahtar kelimeleri okunmadı. | `ScannerNotDetectedId` |
| `.blurry` | Kare çok bulanık: netlik otomatik çekim tabanının (`captureSharpnessFloor`) %80'inin altında. | `ScannerUnreadableId` |
| `.looseCrop` | Kesim kart gibi durmuyor: kenarlar gevşek sınırla bulundu, yazı kesimi doldurmuyor. | `ScannerUnreadableId` |

Bir basışta ilk bulunan sebep karar verir. `.wrongSide` ek bir okuma ister (yaklaşık bir OCR
geçişi); bu okuma yalnız politika bu sebebe bakıyorsa yapılır. Varsayılan ayarda basış eskisi
kadar sürer.

##### `rejectsBeforeAction`: kaç yanlış basış yalnız yönerge gösterir

Varsayılan `0`. Kullanıcıya kartı düzeltmesi için birkaç şans verir. Sayaç bir çekim başarılı olunca ve tarama
yeniden başlayınca sıfırlanır. Eksi değer `0` sayılır.

| Değer | 1. yanlış basış | 2. yanlış basış | 3. yanlış basış |
|---|---|---|---|
| `0` | `action` | `action` | `action` |
| `1` | yönerge | `action` | `action` |
| `2` | yönerge | yönerge | `action` |

Düğmenin ne zaman çıktığı ayrı ayarlardır: `ScannerTimingConfig.manualCaptureHintDelay`
(otomatik çekimsiz geçen saniye) ve `ScannerTimingConfig.maxAutoCaptureFails` (başarısız
otomatik çekim sayısı). Düğmeyi tamamen `manualCaptureFallback = false` kapatır.

##### `wrongSideGuidance`: "kartı çevirin" yönergesi ne zaman çıkar

Yalnız TC kimlikte.

| Değer | Ne zaman |
|---|---|
| `.live` (varsayılan) | Kamera öbür yüzü görmeye devam ettikçe, basmadan önce. Hızlı çekim yolu gerekir. |
| `.manualTap` | Yalnız öbür yüz görünürken Manuel Çek'e basılınca; "kartı çerçeveye yerleştirin" yönergesinin yerine. |
| `.liveAndManualTap` | İkisi birden. |
| `.off` | Hiç. Tarayıcı yine doğru yüzü bekler, yalnız yönerge çıkmaz. |

#### Alan kilitleme

`fieldLocking` açıkken tarayıcı her alanı bir kez geçerli okuyunca kilitler ve o alanı yeniden
aramaz. Gölgede ya da titrek elde bir alanın arada bir okunamaması çekimi geciktirmez.

- TC no ve MRZ kontrol hanesinden geçtiği için aynı değer iki kez okununca kilitlenir. Diğer
  alanlar için üç okuma gerekir.
- Kilit süreyle düşmez. Kart çerçeveden çıkınca ya da kadraj büyük oynayınca düşer; eşik
  `ScannerTimingConfig.fieldLockDropMotion` (varsayılan `15`).
- Çekimden sonra fotoğraftan okunan değerler kilitlenenlerle karşılaştırılır. Harf büyüklüğü,
  aksan ve boşluk farkı sayılmaz.
- Zorunlu bir alan fotoğrafta yoksa ya da farklıysa (üstünde parmak, parlama) tarayıcı,
  tarama boyunca sessizce topladığı en net video karesini aynı şekilde okur. Uyuşursa o
  teslim edilir. İkinci deklanşör yoktur, çekimde tek ses duyulur.
- İkisi de uyuşmazsa ve zorunlu alanların hepsi kilitliyse ilk okunan görüntü kilitli
  değerlerle teslim edilir.

Bu son durumda `RecognizedDocument.fields` teslim edilen görüntüden değil canlı karelerden
gelir. Değerlerin her zaman teslim edilen fotoğraftan okunmasını isteyen entegratör kilitlemeyi
kapatır:

```swift
ScannerAutomation.default.fieldLocking = false
```

Pasaportta ve `imageOnly` profillerde kilitleme yoktur.
TC kimlikte kilitlemeyi kapatmak hızlı çekimi de kapatır
([Hızlı çekim ve çerçeve](#hızlı-çekim-ve-çerçeve)).

#### Düşük ışık eşikleri

Pozlama artışının ve fenerin ne zaman devreye gireceği `ScannerTimingConfig` ile ayarlanır.
Varsayılanlar aşağıdaki gibidir.

| Alan | Varsayılan | Anlamı |
|---|---|---|
| `exposureBoostISO` | `700` | Bu ISO'nun üstü loş sayılır. Normal iç mekân 100–400 civarıdır. |
| `exposureBoostReleaseISO` | `400` | ISO buna inince artış geri alınır. `exposureBoostISO`'dan belirgin düşük olmalı. |
| `exposureBoostDelay` | `1.5` | Artıştan önce sahnenin loş kalması gereken süre (sn). |
| `exposureBoostEV` | `0.7` | Artış miktarı (EV). Yükseldikçe görüntü aydınlanır ama gürültü artar, açık renkli kart patlayabilir. |
| `autoTorchISO` | `1400` | `autoTorch` açıkken fenerin yanabileceği ISO. |
| `autoTorchDelay` | `4.0` | Fener için belge bulunamadan geçmesi gereken süre (sn). Belge kadrajdayken fener kendiliğinden açılmaz. |

```swift
// Gölgede daha erken ve daha güçlü aydınlat
ScannerTimingConfig.default.exposureBoostISO = 500
ScannerTimingConfig.default.exposureBoostEV = 1.0
ScannerTimingConfig.idBack.exposureBoostISO = 500   // arka yüz kendi ayarını kullanır
ScannerTimingConfig.idBack.exposureBoostEV = 1.0
```

#### Fener düğmesi

3.3.1'den itibaren kullanıcının fener kararı korunur: kapattığı fener kendiliğinden yeniden yanmaz,
yaktığı fener kart kadraja girince sönmez. `externalTorchOn` ile gelen değişiklik de kullanıcının
kararı sayılır. Arka yüz taraması yeni bir taramadır: otomatik yanan fener söner. Ortam karanlıksa ve
kullanıcı feneri kapatmadıysa yeniden yanabilir.

Fener düğmesini (tarayıcının kendi düğmesi ve hazır kimlik ekranının üst çubuğundaki düğme)
`ScannerConfiguration.showsTorchButton` ile gizlersiniz. Varsayılan olarak görünür.

```swift
// Tüm tarayıcılar için
ScannerConfiguration.showsTorchButtonDefault = false


// Yalnız bir tarayıcı için
var cfg = ScannerConfiguration.default
cfg.showsTorchButton = false
```

Kontrast destekli ikinci tespit geçişi kapatılamaz; ekranda görünmez, yalnızca tespiti kurtarır.
Pozlama artışını `exposureBoost` kapatır. Çekim titreşimini
`SDKHapticConfig` ile (modül bazında da) kapatabilirsiniz. `.fixedFrame` modunda lens hiç değişmez;
iki lens anahtarının yalnızca `.dynamicQuad` modunda bir etkisi vardır.

#### Lens senaryoları

Tarayıcı her zaman geniş lensle açılır.

| Senaryo | `ultraWideLensSwitch` | `wideLensRecovery` | Sonuç |
|---|---|---|---|
| Kart çok yakın, geniş lens netleyemiyor | açık | — | Ultra-geniş lense geçer, "uzaklaştırın" der. Geçişten sonra 4 sn boyunca (`lensCommitHoldDuration`) lens değişmez. |
| Ultra-genişe geçildi, kart kadrajda küçüldü ve 2 sn görünmedi | açık | açık | Geniş lense döner. |
| Ultra-genişe geçildi, kart görünüyor ama bekleme süresinden sonra da netlenmiyor | açık | açık | Kart aslında yakın değilmiş; geniş lense döner. |
| Yukarıdaki iki durum | açık | **kapalı** | Ultra-geniş lenste kalır. Kart kadrajda küçükse kullanıcının yaklaştırması gerekir; tarama ekranı kapanınca lens sıfırlanır. |
| Kart çok yakın | **kapalı** | fark etmez | Geçiş olmaz, geniş lenste kalır. |

### Diğer Davranışlar

- Dokunarak odaklama (sarı odak göstergesi). Sabit çerçevede belge oturunca odak bir kez daha
  tetiklenir; nokta değişmediği için sürekli AF'e aynı noktayı ikinci kez yazmak hiçbir işe
  yaramıyordu.

---

## ⚠️ KYC Akışı İçinde Kullanmayın (Bypass)

Kural tarayıcıyı kullanmanızı yasaklamaz; yasak olan, sonucu kendiniz yüklemektir. KYC akışında:

| Yapılış | Sonuç |
|---|---|
| Override ekranında `IdentityScannerView` → `vm.scanFront(document:)` / `vm.scanBack(document:)` | ✅ Doğru. SDK'nın kendi kimlik ekranı da tam olarak bunu yapar. |
| `RecognizedDocument`'i kendi HTTP isteğinizle göndermek | ❌ `upload` / `sendStep` gitmez, akış sunucuda ilerlemez. |

`vm.scanFront(document:)` tarayıcının sonucunu işler ve yükler. Kendi kameranızın görüntüsü için
`vm.scanFront(image:)` vardır: tarayıcıyı çalıştırmaz, verilen görüntüye OCR yapar ve yükler,
görüntünün nereden geldiğini bilmez. İki yol arasındaki kalite farkı da
buradan doğar. Örnek ve iki yolun karşılaştırması:
[IdCard rehberi](../../IdentifySample/Modules/IdCard/IdCard.md#kendi-tasarımınızla-override).

3.3.0'dan itibaren TC kimlikte bir istisna var: tarayıcının `croppedImage`'ını değiştirmeden
`vm.scanFront(image:)` / `scanBack(image:)`'a verirseniz okuma `document:` yolundaki gibi yapılır
([Hızlı çekim ve çerçeve](#hızlı-çekim-ve-çerçeve)).

Akış dışında (form ön-doldurma, belge arşivleme, şube içi araçlar) tarayıcıyı tek başına
kullanabilirsiniz.
