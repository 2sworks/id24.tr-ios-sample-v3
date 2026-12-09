# Lokalizasyon — Dil Desteği ve Metin Override

> 3.1.0 ile İngilizcenin dil kodu `.eng` yerine `.en` oldu. `.eng` eski ad olarak derlenmeye
> devam ediyor. Ayrıntı: [3.1.0 Değişiklik Rehberi](migration-3.1.0.md).

SDK beş dille gelir: Türkçe, İngilizce, Almanca, Azerbaycanca ve Rusça. Ekrandaki her metnin
bir anahtarı vardır (`SDKKeyword`) ve her birini kendi metninizle değiştirebilirsiniz.

← [README'ye dön](../../README.md) · İlgili: [Tema](theming.md) · [ReadAloud](../../IdentifySample/Modules/ReadAloud.md)

---

## Dil Seçimi

Dili `IdentifyManager` üzerinden seçersiniz. Varsayılan Türkçedir; tanınmayan bir dil gelirse
İngilizce kullanılır.

```swift
IdentifyManager.shared.sdkLang = .en     // .tr / .en / .de / .az / .ru
```

| `SDKLang` | Dil | STT kodu |
|---|---|---|
| `.tr` | Türkçe | `tr` |
| `.en` | İngilizce | `en` |
| `.de` | Almanca | `de` |
| `.az` | Azerbaycanca | `az` |
| `.ru` | Rusça | `ru` |

Seçtiğiniz dil ekran metinlerinin yanında konuşma tanımanın (Speech modülü) ve sesli okumanın
(Read-Aloud) dilini de belirler.

> OCR'ın ayrı bir ayarı var: `setupSDK(idCardLang:)`, belgenin üzerindeki yazının dilidir.

---

## Metinleri Okumak

SDK bütün metinleri `SDKKeyword` üzerinden çözer. Kendi ekranınızda SDK'nın kullandığı metnin
aynısını göstermek için:

```swift
let title = SDKLocalization.shared.translate(.connect)
```

---

## Metinleri Ezmek (Override)

Üç yolu var. Hepsi çalışma zamanında uygulanır; `setupSDK`'dan önce çağırın.

### 1. Tek metin

```swift
SDKLocalization.shared.setOverride(key: .connect, language: .tr, value: "Bağlan")
```

### 2. Toplu sözlük

```swift
SDKLocalization.shared.registerOverrides([
    .tr: ["Connect": "Bağlan", "SelfieFrameInstruction": "Yüzünüzü çerçeveye alın"],
    .en: ["Connect": "Connect"]
])
```

Sözlük anahtarı `SDKKeyword`'ün ham değeridir ve büyük/küçük harfe duyarlıdır (`.connect` için
`"Connect"`).

### 3. Dosyadan yükleme

Metinleri bir JSON dosyasına koyup tek seferde yükleyebilirsiniz. Her dil için ayrı bir dosya
hazırlayın. Dosyayı sunucudan indirirseniz metinleri uygulamayı güncellemeden değiştirmiş
olursunuz.

Dosya tek seviyeli bir sözlüktür. Anahtar `SDKKeyword`'ün ham değeri, değer o dildeki metindir.
İç içe nesne, dizi ya da sayı kullanmayın. `*Tts` ile biten anahtarlar sesli okunan cümleyi
değiştirir.

`sdk_texts_tr.json`:

```json
{
  "Connect": "Bağlan",
  "SelfieFrameInstruction": "Yüzünüzü çerçeveye alın",
  "SelfieTts": "Lütfen yüzünüzü ekrandaki çerçeveye hizalayın."
}
```

Dosyayı Xcode'da projenize ekleyin ve uygulama hedefinizi işaretleyin (Target Membership).
Hedefe eklenmeyen dosya `Bundle.main` içinde bulunmaz.

```swift
if let url = Bundle.main.url(forResource: "sdk_texts_tr", withExtension: "json") {
    SDKLocalization.shared.loadOverrides(from: url, language: .tr)
}
```

Dosya okunamazsa ya da biçimi yanlışsa `loadOverrides` `false` döner ve hiçbir metni
değiştirmez. Dosyada olmayan anahtarlar SDK'nın kendi metniyle kalır.

`clearOverrides()` bütün ezmeleri kaldırır, `clearCache()` çeviri önbelleğini yeniler.

---

## Sesli Okuma Metinleri

Modül yönergelerinin sesli halleri de aynı sistemden geçer. Her modülün bir `*Tts` anahtarı
vardır (ör. `.selfieTts`), yani sesli metni ekrandaki metne dokunmadan değiştirebilirsiniz:

```swift
SDKLocalization.shared.setOverride(
    key: .selfieTts, language: .tr,
    value: "Lütfen yüzünüzü ekrandaki çerçeveye hizalayın."
)
```

Ayrıntı: [ReadAloud rehberi](../../IdentifySample/Modules/ReadAloud.md).

---

## İpuçları

- Override, `SDKKeyword.rawValue` ile eşleşir. 400'den fazla anahtarın tam listesi SDK'daki
  `SDKKeyword` enum'ında. Bir metnin anahtarını ilgili modülün rehberinde de bulabilirsiniz.
- SDK'nın kendi dil seçicisi yok. Dili kendi arayüzünüzde seçtirip
  `IdentifyManager.shared.sdkLang`'i güncelleyin; örnek uygulamanın giriş ekranındaki bayrak düğmesi
  böyle çalışır. Temadaki `.langButton` simgesi başlıktaki marka işaretinin eski adıdır.
