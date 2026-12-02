# Randevulu Görüşme (3.3.1)

Müşteri görüşme sırasında beklemek yerine randevu alabilir. Randevu görüşme ekranından alınır,
saati oradan değiştirilir ve oradan iptal edilir. SDK'nın hazır ekranlarını kullanıyorsanız ekran
yazmanız gerekmez.

← [README'ye dön](../../README.md) · İlgili: [CallScreen](../../IdentifySample/Modules/CallScreen/CallScreen.md) · [Oturum Çıkışları](session-exit.md)

---

## Ne zaman açılır?

İki koşul birlikte sağlanmalı:

1. Projede randevu açık: sunucu oda yanıtında `appointment_enabled: true` döndürür. Değer JSON
   `true` olmalıdır, `"1"` ya da `1` sayılmaz.
2. Arayüz randevu ekranlarını çiziyor: `SDKViewRegistry.supportsAppointmentFlow`.

| `supportsAppointmentFlow` | Sonuç |
|---|---|
| `nil` (varsayılan) | Hiçbir ekranı override etmediyseniz açık. Herhangi bir ekranı override ettiyseniz kapalı |
| `true` | Açık. Kendi görüşme ekranınız varsa randevu ekranlarını da çizmelisiniz ([aşağıda](#kendi-görüşme-ekranınızda)) |
| `false` | Kapalı |

```swift
registry.supportsAppointmentFlow = true      // setupSDK'dan önce
coordinator.prepareForSetup()                // değer burada okunur
```

`SDKFlowHostView`'ı `setupSDK`'dan sonra kuruyorsanız (ör. UIKit'te kurulum bitince sunmak) kayıt
defterini kendiniz verin. Vermezseniz randevu kapalı kalır ve loga uyarı yazılır:

```swift
coordinator.prepareForSetup(viewRegistry: registry)
```

Akış kapalıyken görüşme ekranı randevusuz çalışır, müşteri doğrudan sıraya girer.

## Müşteri ne görür?

1. Görüşme ekranı açılınca randevu durumu okunur. Okunamazsa "Tekrar Dene" ve "Şimdi Görüş" çıkar.
2. Randevu yoksa "Şimdi Görüş" ve "Randevu Al" seçenekleri gelir. "Şimdi Görüş" müşteriyi sıraya
   alır.
3. "Randevu Al" gün ve saat seçimini, sonra onayı açar. Onaydan sonra randevu kartı gelir.
4. Kartta saat değiştirme, iptal ve çıkış vardır. Randevuya az kala "Randevuya Katıl" açılır
   (süreyi sunucu verir, varsayılan 15 dk).
5. Saat gelince müşteri bekleme ekranında temsilciyi bekler. Temsilci gelmezse ve sunucu müşteriyi
   normal sıraya alırsa bekleme ekranında bunu söyleyen bir yazı çıkar.

Temsilci ararsa çağrı her zaman öne gelir. Randevu saatine kısa süre kala (varsayılan 30 dk) saat
değiştirilemez. Değişiklik hakkı bittiyse uyarı çıkar. İptalden sonra bir süre (varsayılan 24 saat)
yeni randevu alınamaz. Bu süreleri sunucu verir.

## Uygulamanın okuduğu bilgiler

```swift
let m = IdentifyManager.shared
m.appointment                                  // SDKAppointmentInfo?, randevu yoksa nil
m.onAppointmentChanged = { info in             // ana thread
    guard let info else { return }             // iptal edildi ya da sunucu kapattı
    print(info.id, info.startsAt, info.endsAt)
}
```

| `SDKAppointmentInfo` | Anlam |
|---|---|
| `id` | Randevunun kimliği. Saat değişince yenisi gelir |
| `startsAt`, `endsAt` | Başlangıç ve bitiş, sunucudan geldiği gibi. Müşteriye bu saati gösterin, cihazın saat dilimine çevirmeyin |
| `startsAtEpochMillis`, `endsAtEpochMillis` | Aynı anlar, epoch milisaniye. Takvim ya da hatırlatma kurmak için |

Daha önce alınmış randevu da ilk okumada bildirilir. Aynı bilgi `eventDelegate`'e
`appointment.changed` olayıyla gelir ([Event Sistemi](events.md)).

Müşteri kartta "Çık"ı onaylarsa oturum `cancelled / userExited` ile biter. Randevu geçerli kalır.
Socket 4000 ile kapanır, kayıtlarda `hostExit` (4102) görünür.

## Kendi görüşme ekranınızda

`SDKCallScreenViewModel.appointment` bir `SDKAppointmentController`'dır. Çizilecek ekranı
`appointment.view.screen` söyler. Panel ekranlarını SDK'ya çizdirebilirsiniz:

```swift
struct MyCallView: View {
    @EnvironmentObject var coordinator: SDKFlowCoordinator
    @StateObject private var vm = SDKCallScreenViewModel()

    @ViewBuilder var waiting: some View {
        if vm.appointment.view.screen.isPanel {
            SDKAppointmentPanelView(controller: vm.appointment) {
                vm.exitFromAppointment(coordinator: coordinator)   // "Çık" onayı
            }
        } else {
            myWaitingScreen(vm.appointment.view)
        }
    }
}
```

`onExit` vermezseniz kartta çıkış düğmesi görünmez.

| `screen` | Kim çizer | İçerik |
|---|---|---|
| `loading`, `statusError`, `selection`, `slots`, `confirm`, `result`, `card` | `SDKAppointmentPanelView` ya da siz (`isPanel` `true`) | Randevu ekranları |
| `queueWait` | Sizin bekleme ekranınız | `canBookFromWait` ise "Randevu Al" (`bookFromWait()`); `queueFallbackText` doluysa o yazı |
| `appointmentWait` | Sizin bekleme ekranınız | Sıra yerine randevu bilgisi (`view.wait`) |
| `none` ve tanımadığınız değer | Sizin görüşme ekranınız | Randevu akışı kapalı ya da çağrı geldi |

Panel ekranlarını da kendiniz çizecekseniz kullanıcının yaptığını şu metotlarla bildirin:

| Ekran | Metotlar |
|---|---|
| Durum okunamadı | `retryStatus()`, `talkNow()` |
| Seçim | `talkNow()`, `book()` |
| Gün ve saat | `selectDate(_:)`, `selectSlot(_:)`, `reloadSlots()`, `back()` |
| Onay ve sonuç | `confirm()`, `previous()` (saat listesine), `back()` (vazgeç), `resultOk()` |
| Kart | `joinNow()`, `changeTime()`, `askCancel()`, `dismissCancel()`, `confirmCancel()`, `dismissNoChanges()` |
| Mesaj | `noticeOk()` |

Metinler `Appointment…` anahtarlarındadır, beş dilde gelir ve
[Lokalizasyon](localization.md) ile değişir.

> Örnek uygulamadaki `CallScreenCustomView` randevu ekranlarını çizmez. O ekranı taktığınızda
> randevu kapalı kalır; açmak için yukarıdaki kodu ekleyip `supportsAppointmentFlow = true` verin.
