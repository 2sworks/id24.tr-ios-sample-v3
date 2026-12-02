# Ekran Koruması (3.3.1)

SDK ekranlarını ekran görüntüsünde ve ekran kaydında boş gösterir. Kullanıcı ekranda her şeyi
normal görür. Varsayılan kapalıdır.

← [README'ye dön](../../README.md) · İlgili: [Özelleştirme](customization.md)

---

## Açmak

```swift
IdentifyManager.shared.screenCaptureProtectionEnabled = true   // setupSDK'dan önce
```

- Değeri akış başlamadan verin. Akış sürerken değişirse açık ekran baştan kurulur.
- SDK test ve canlı ortamı ayırt etmez. Yalnız canlıda açmak istiyorsanız koşulu siz yazın:

```swift
#if !DEBUG
IdentifyManager.shared.screenCaptureProtectionEnabled = true
#endif
```

## Kendi sayfalarınız

SDK kendi ekranlarını ve kendi açtığı sayfaları korur. Akış içinde sizin açtığınız `sheet` ya da
`fullScreenCover` için içeriğe `.sdkScreenCaptureProtected()` ekleyin. `presentationDetents`
kullanıyorsanız onu sonra yazın:

```swift
.sheet(isPresented: $showInfo) {
    MyInfoSheet()
        .sdkScreenCaptureProtected()
        .presentationDetents([.medium])   // iOS 16+
}
```

Koruma kapalıyken bu modifier görünümü olduğu gibi bırakır.

## Korunmayan yerler

| Yer | Neden |
|---|---|
| Canlılık (`livenessDetection`) ekranı, sunucuda `liveness_recording` açıksa | SDK bu ekranı kendisi kaydediyor, korunsa kayıt boş çıkar. Selfie + Canlılık ekranı korunur |
| Fotoğraf ve dosya seçici, iOS uyarıları | Bu pencereleri sistem çizer |

> Koruma, iOS'un güvenli metin alanının çizim katmanını kullanır. İleride bir iOS sürümünde bu
> katman bulunamazsa ekran korumasız gösterilir ve loga bir kez uyarı yazılır. Ekran yansıtma
> (AirPlay, kablo) denenmedi.
