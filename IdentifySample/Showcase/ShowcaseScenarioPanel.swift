//
//  ShowcaseScenarioPanel.swift
//  IdentifySample
//
//  Showcase'te modülleri SENARYO bazında denemek için yüzen butonla açılan popup.
//
//  Gerçek akışta modüllerin davranışını iki şey belirler: oturum açılışında backend'in
//  döndürdüğü bayraklar (`hide_call_answer_screen`, `liveness_recording`, …) ve görüşme
//  sırasında socket'ten gelen aksiyonlar (`.incomingCall`, `.startTransfer`, …). Backend
//  olmadan bunların hiçbiri tetiklenemediği için showcase'te modül tek bir durumda
//  donuk kalıyordu.
//
//  Panel ikisini de elle sürer:
//    • Bayraklar doğrudan `IdentifyManager.shared` üzerine yazılır (mock oturum verisi
//      gibi; katalog kapanırken ShowcaseMockData.restore() ile temizlenir).
//    • Socket aksiyonları `IdentifyManager.shared.socketMessageListener` üzerinden
//      gönderilir — SDK'nın kendi socket'inin kullandığı yolun AYNISI, yani ekran
//      gerçek akıştaki gibi tepki verir.
//

import SwiftUI
import IdentifySDK

// MARK: - Panelin tek bir satırı

/// Popup'ta gösterilecek bir bayrak (toggle) ya da aksiyon (buton).
enum ShowcaseControl: Identifiable {

    /// Sunucudan gelen bir bool. Oturum açılışında okunduğu için değişiklik ancak modül
    /// yeniden kurulunca görünür; popup kapanınca ekran otomatik yeniden kurulur.
    case flag(title: String, note: String, get: () -> Bool, set: (Bool) -> Void)

    /// Tek seferlik tetik.
    ///
    /// - Parameter reloads: `true` ise değişiklik modülün KURULUMUNU etkiler (oturum verisi,
    ///   belge türü, deneme hakkı) ve ekran yeniden kurulur. `false` ise etki canlı
    ///   ViewModel üzerindedir (socket aksiyonları) — yeniden kurmak o durumu siler.
    case action(title: String, note: String, reloads: Bool = true, run: () -> Void)

    /// Elle girilen değer. Yazıldıkça kaydedilir; popup kapanınca modül yeniden kurulur.
    case text(title: String, note: String, placeholder: String, keyboard: UIKeyboardType = .default,
              get: () -> String, set: (String) -> Void)

    var id: String {
        switch self {
        case .flag(let title, _, _, _):    return "flag-" + title
        case .action(let title, _, _, _):  return "action-" + title
        case .text(let title, _, _, _, _, _): return "text-" + title
        }
    }
}

// MARK: - Kontrol grubu

/// Birbirine bağlı kontroller tek başlık altında toplanır; kontroller o başlığın alt
/// maddeleridir (ör. "Deneme hakkı" grubunun altında "5 hak" ve "0 hak").
struct ShowcaseScenarioGroup: Identifiable {
    let title: String
    /// Grubun ne anlattığı; tek satır.
    let note: String
    let controls: [ShowcaseControl]
    /// Adımların SIRAYLA uygulanması gerekiyorsa alt maddeler numaralandırılır.
    var isOrdered: Bool = false

    var id: String { title }
}

// MARK: - Hazırlanıyor / reproduce durumu

/// Senaryo değişikliğini "Hazırlanıyor" örtüsü altında uygulayan paylaşılan durum.
///
/// Her senaryo için akış aynıdır: örtü açılır → değişiklik uygulanır → örtü kapanır ve ekran
/// yeni hâliyle görünür. Geri sayım yok; kullanıcı sayıyı değil sonucu bekler.
///
/// İki senaryo türü vardır ve ayrım davranışı belirler:
/// - **Kurulum senaryoları** (bayraklar, belge türü, deneme hakkı, oturum verisi) modül
///   KURULURKEN okunur; örtü altında modül sıfırdan kurulur (`reloadToken`).
/// - **Canlı senaryolar** (socket aksiyonları) ekrandaki ViewModel'e etki eder; modül
///   yeniden kurulmaz, yoksa aksiyonun ürettiği durum hemen silinirdi. Onlarda aksiyonun
///   kendisi örtü altında çalıştırılır, böylece örtü kalkarken ekran değişmiş olur.
@MainActor
final class ShowcaseScenarioState: ObservableObject {

    static let shared = ShowcaseScenarioState()

    /// Örtü açık mı.
    @Published private(set) var isPreparing = false
    /// Canlı ekranın kimliği; değişince SwiftUI modülü sıfırdan kurar.
    @Published private(set) var reloadToken = UUID()

    /// Örtünün açık kalacağı süre. Ekranın "bir şey oldu" hissini vermesi için görünür,
    /// beklemeyi uzatmayacak kadar kısa.
    private let prepareDuration: UInt64 = 900_000_000

    /// Örtü altında çalıştırılacak iş (socket aksiyonu).
    private var pendingWork: (() -> Void)?
    /// Modülün yeniden kurulması gerekiyor mu.
    private var needsReload = false
    private var task: Task<Void, Never>?

    private init() {}

    /// Bir bayrak değişti: uygulanması için modül yeniden kurulmalı.
    func flagChanged() {
        needsReload = true
    }

    /// Bir aksiyona basıldı.
    ///
    /// - Parameters:
    ///   - reloads: Aksiyon modülün kurulumunu etkiliyorsa `true`; canlı ViewModel'e
    ///     etki eden socket aksiyonlarında `false`.
    ///   - work: Örtü açıldıktan sonra çalıştırılacak iş.
    func actionTapped(reloads: Bool, work: @escaping () -> Void) {
        if reloads {
            // Kurulum verisi: hemen yazılır, etkisi yeniden kurulumda görünür.
            work()
            needsReload = true
        } else {
            // Canlı etki: örtü altında çalışsın ki örtü kalkarken ekran değişmiş olsun.
            pendingWork = work
        }
    }

    /// Popup kapandı: bekleyen değişiklik varsa "Hazırlanıyor" örtüsü altında uygulanır.
    func sheetClosed() {
        guard needsReload || pendingWork != nil else { return }
        prepare()
    }

    private func prepare() {
        task?.cancel()
        task = Task { @MainActor in
            isPreparing = true
            try? await Task.sleep(nanoseconds: prepareDuration)
            if Task.isCancelled { isPreparing = false; return }

            pendingWork?()
            pendingWork = nil
            if needsReload {
                reloadToken = UUID()      // modül sıfırdan kurulur
                needsReload = false
            }
            isPreparing = false
        }
    }
}

// MARK: - Senaryo popup'ı

/// Senaryo gruplarını popup olarak gösterir; modül ekranı tam ekran kalır.
struct ShowcaseScenarioSheet: View {

    let groups: [ShowcaseScenarioGroup]
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    /// Toggle'lar `IdentifyManager` üzerindeki değerleri okuduğu için yeniden çizim
    /// elle tetiklenir.
    @State private var revision = 0

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: IDSpacing.lg) {
                    Text("Bayraklar oturum açılışında backend'den gelir; aksiyonlar görüşme sırasında socket'ten. Buradan gönderilen aksiyon SDK için sunucudan gelenle aynıdır.")
                        .font(.system(size: 11))
                        .foregroundColor(IDColor.adaptiveSubtitle(for: colorScheme))

                    ForEach(groups) { group in
                        groupBlock(group)
                    }
                }
                .padding(IDSpacing.lg)
                .id(revision)
            }
            .background(IDColor.adaptiveBackground(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Senaryo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Kapat") { dismiss() }
                        .font(IDFont.caption(.semibold))
                }
            }
        }
        .navigationViewStyle(.stack)
        .onDisappear { ShowcaseScenarioState.shared.sheetClosed() }
    }

    // MARK: Grup bloğu

    private func groupBlock(_ group: ShowcaseScenarioGroup) -> some View {
        VStack(alignment: .leading, spacing: IDSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title)
                    .font(IDFont.bodyRegular(.semibold))
                    .foregroundColor(IDColor.adaptiveTitle(for: colorScheme))
                Text(group.note)
                    .font(.system(size: 10))
                    .foregroundColor(IDColor.adaptiveSubtitle(for: colorScheme))
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Alt maddeler: sol kenarda dikey çizgiyle girintili.
            HStack(alignment: .top, spacing: IDSpacing.sm) {
                Rectangle()
                    .fill(IDColor.adaptiveBorder(for: colorScheme))
                    .frame(width: 2)
                VStack(alignment: .leading, spacing: IDSpacing.sm) {
                    ForEach(Array(group.controls.enumerated()), id: \.element.id) { index, control in
                        row(control, bullet: group.isOrdered ? "\(index + 1)." : "•")
                    }
                }
            }
            .padding(.leading, 2)
        }
        .padding(IDSpacing.md)
        .background(
            RoundedRectangle(cornerRadius: IDRadius.md)
                .fill(IDColor.adaptiveSurface(for: colorScheme))
        )
    }

    // MARK: Satır

    @ViewBuilder
    private func row(_ control: ShowcaseControl, bullet: String) -> some View {
        switch control {

        case .flag(let title, let note, let get, let set):
            HStack(alignment: .top, spacing: 6) {
                Text(bullet)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(IDColor.adaptiveSubtitle(for: colorScheme))
                    .padding(.top, 3)
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(isOn: Binding(get: get, set: { newValue in
                        set(newValue)
                        ShowcaseScenarioState.shared.flagChanged()
                        revision += 1
                    })) {
                        Text(title).font(IDFont.caption(.medium))
                    }
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundColor(IDColor.adaptiveSubtitle(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

        case .action(let title, let note, let reloads, let run):
            Button {
                // İş örtü açıldıktan sonra uygulanır; örtü kalkarken ekran değişmiş olur.
                ShowcaseScenarioState.shared.actionTapped(reloads: reloads, work: run)
                revision += 1
                // Aksiyonun sonucu ekranda görülecek: popup kapanır.
                dismiss()
            } label: {
                HStack(alignment: .top, spacing: 6) {
                    Text(bullet)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(IDColor.adaptiveSubtitle(for: colorScheme))
                        .padding(.top, 3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(IDFont.caption(.medium))
                        Text(note)
                            .font(.system(size: 10))
                            .foregroundColor(IDColor.adaptiveSubtitle(for: colorScheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Image(systemName: "play.fill")
                        .font(.system(size: 9))
                        .foregroundColor(IDColor.adaptiveSubtitle(for: colorScheme))
                        .padding(.top, 3)
                }
                .foregroundColor(IDColor.adaptiveTitle(for: colorScheme))
                .multilineTextAlignment(.leading)
            }

        case .text(let title, let note, let placeholder, let keyboard, let get, let set):
            HStack(alignment: .top, spacing: 6) {
                Text(bullet)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(IDColor.adaptiveSubtitle(for: colorScheme))
                    .padding(.top, 3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(IDFont.caption(.medium))
                    ShowcaseTextInput(placeholder: placeholder, keyboard: keyboard, initial: get()) {
                        set($0)
                        ShowcaseScenarioState.shared.flagChanged()
                    }
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundColor(IDColor.adaptiveSubtitle(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Paneldeki metin alanı. Metin kendi durumunda tutulur: panel `revision` artırmadığı için
/// yazarken alan yeniden kurulmaz, klavye kapanmaz.
private struct ShowcaseTextInput: View {
    let placeholder: String
    let keyboard: UIKeyboardType
    let onChange: (String) -> Void
    @State private var text: String

    init(placeholder: String, keyboard: UIKeyboardType, initial: String, onChange: @escaping (String) -> Void) {
        self.placeholder = placeholder
        self.keyboard = keyboard
        self.onChange = onChange
        _text = State(initialValue: initial)
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .font(IDFont.bodyRegular())
            .textFieldStyle(.roundedBorder)
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .onChange(of: text) { onChange($0) }
    }
}

// MARK: - Cooldown örtüsü

/// Senaryo değişikliğinden sonra "Senaryo uygulanıyor 3…1" örtüsünü gösterir ve geri sayım
/// bitince içeriği sıfırdan kurar.
private struct ShowcaseCooldownModifier: ViewModifier {

    @ObservedObject private var state = ShowcaseScenarioState.shared

    func body(content: Content) -> some View {
        content
            // Token değişince SwiftUI modülü yeni bayraklarla sıfırdan kurar.
            .id(state.reloadToken)
            .overlay {
                if state.isPreparing {
                    ZStack {
                        Color.black.opacity(0.72)
                        VStack(spacing: IDSpacing.md) {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(1.3)
                            Text("Hazırlanıyor")
                                .font(IDFont.bodyLarge(.semibold))
                                .foregroundColor(.white)
                            Text("Senaryo uygulanıyor, ekran yeni hâliyle açılacak")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.75))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, IDSpacing.xl)
                        }
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: state.isPreparing)
    }
}

extension View {
    /// Senaryo geri sayımını ve yeniden kurulumu bu görünüme uygular.
    func showcaseScenarioCooldown() -> some View {
        modifier(ShowcaseCooldownModifier())
    }
}

// MARK: - Yüzen tetik

/// Modül ekranının üstüne küçük bir yüzen buton koyar; basınca senaryo popup'ı açılır.
private struct ShowcaseScenarioOverlay: ViewModifier {

    let groups: [ShowcaseScenarioGroup]
    @State private var showsSheet = false

    private var controlCount: Int { groups.reduce(0) { $0 + $1.controls.count } }

    func body(content: Content) -> some View {
        content
            .showcaseScenarioCooldown()
            .overlay(alignment: .topTrailing) {
                Button {
                    showsSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12, weight: .semibold))
                        Text("\(controlCount)")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.55), in: Capsule())
                }
                .padding(.top, 10)
                .padding(.trailing, 12)
                .accessibilityLabel("Senaryo ayarları")
            }
            .sheet(isPresented: $showsSheet) {
                ShowcaseScenarioSheet(groups: groups)
            }
    }
}

extension View {
    /// Ekranı tam ekran bırakarak senaryo popup'ını ekler.
    func showcaseScenarios(_ groups: [ShowcaseScenarioGroup]) -> some View {
        modifier(ShowcaseScenarioOverlay(groups: groups))
    }
}

// MARK: - Socket sürücüsü

/// Socket aksiyonlarını ekrandaki SDK ViewModel'ine iletir.
///
/// `IdentifyManager.shared.socketMessageListener` ekrandaki ViewModel'dir (modül kendini
/// açılışta dinleyici olarak atar). Gerçek socket de mesajları buraya yazar; panelin
/// gönderdiği aksiyon ile sunucunun gönderdiği aksiyon arasında SDK açısından fark yoktur.
@MainActor
enum ShowcaseSocketDriver {

    static func send(_ action: SDKCallActions) {
        IdentifyManager.shared.sdkSocketActions = action
        IdentifyManager.shared.socketMessageListener?.listenSocketMessage(message: action)
    }

    /// Ekrandaki görüşme ViewModel'i (dinleyici olarak kendini atar).
    static var callViewModel: SDKCallScreenViewModel? {
        IdentifyManager.shared.socketMessageListener as? SDKCallScreenViewModel
    }

    /// Kopma ekranını kapatır ve SDK'nın "zaten gösteriliyor" bayrağını temizler.
    ///
    /// Senaryo listesinde kopma tetiği yok; bu yalnız emniyet kemeridir — SDK başka bir
    /// nedenle (gerçek ağ kesintisi) kopma ekranını açtıysa modülden çıkışta temizlenir.
    static func recoverConnection() {
        callViewModel?.showLostConnection = false
        IdentifyManager.shared.isAlreadyShowingReConnectScreen = false
    }
}

// MARK: - Modül senaryoları

/// Her modülün senaryo grupları. `ShowcaseDetailView` modül id'siyle buradan okur; liste
/// boşsa o modülde senaryo butonu gösterilmez. Birbirine bağlı kontroller aynı grubun alt
/// maddeleridir.
///
/// Yalnız **public** SDK yüzeyi kullanılır: `IdentifyManager` üzerindeki oturum bayrakları
/// ve `socketMessageListener`. Modülün kendi ViewModel'indeki (ör. canlılık adım izinleri)
/// değerler showcase'ten erişilemez — onları sunucu belirler.
@MainActor
enum ShowcaseScenarios {

    static func groups(for id: String) -> [ShowcaseScenarioGroup] {
        let m = IdentifyManager.shared

        switch id {

        // MARK: Görüntülü görüşme
        case "callScreen":
            return [
                .init(title: "Oturum bayrakları",
                      note: "Backend oturum açılışında döndürür; değişince ekran yeniden kurulur.",
                      controls: [
                        .flag(title: "hide_call_answer_screen",
                              note: "Açıkken çalma ekranı gösterilmez, çağrı anında yanıtlanır.",
                              get: { m.hideCallAnswerScreen }, set: { m.hideCallAnswerScreen = $0 }),
                        .flag(title: "bigCustomerCam",
                              note: "Görüşmede müşteri kamerası büyük, temsilci küçük kutuda.",
                              get: { m.showBigCustomerCam }, set: { m.showBigCustomerCam = $0 }),
                        .flag(title: "signLangSupport",
                              note: "Açıkken görüşme ekranı açılışında TAM EKRAN işaret dili tercihi sunulur; \"Devam\" ile kapanıp görüşmeye dönülür. Gerçek akıştaki davranış budur.",
                              get: { m.connectToSignLang }, set: { m.connectToSignLang = $0 })
                      ]),

                .init(title: "Gelen çağrı zili",
                      note: "Yalnız çalma ekranında devreye girer.",
                      controls: [
                        .flag(title: "Zil sesi",
                              note: "Sistem zil sesi; sessiz modda iOS kısıtı gereği çalmaz.",
                              get: { m.incomingCallRingtoneEnabled }, set: { m.incomingCallRingtoneEnabled = $0 }),
                        .flag(title: "Zil titreşimi",
                              note: "CoreHaptics ile sessiz modda da hissedilir. iPad'de Taptic Engine yoktur.",
                              get: { m.incomingCallVibrationEnabled }, set: { m.incomingCallVibrationEnabled = $0 })
                      ]),

                .init(title: "Arka kamera odağı",
                      note: "Görüşmede arka kameraya geçilince devreye girer; ayarlar görüşme başlamadan verilir.",
                      controls: [
                        .flag(title: "backCameraFocusEnabled",
                              note: "Açıkken arka kamera yakına sürekli odaklanır. Kapalıyken kameranın kendi odağı kalır.",
                              get: { m.backCameraFocusEnabled }, set: { m.backCameraFocusEnabled = $0 }),
                        .flag(title: "tapToFocusEnabled",
                              note: "Açıkken görüntüye dokununca o noktaya odaklanır. Kapalıyken dokunuşu uygulama karşılar.",
                              get: { m.tapToFocusEnabled }, set: { m.tapToFocusEnabled = $0 }),
                        .flag(title: "swapsLayoutOnBackCamera",
                              note: "Açıkken arka kamerada kullanıcının görüntüsü büyük ekrana geçer.",
                              get: { m.swapsLayoutOnBackCamera }, set: { m.swapsLayoutOnBackCamera = $0 }),
                        .flag(title: "showsFocusIndicator",
                              note: "SDKTheme.shared.capture.showsFocusIndicator. Kapalıyken odak çalışır, kare çizilmez.",
                              get: { SDKTheme.shared.capture.showsFocusIndicator ?? true },
                              set: { SDKTheme.shared.capture.showsFocusIndicator = $0 }),
                        .action(title: "focusBackCameraAtCenter()",
                                note: "Arka kamerayı ortaya odaklar. Ön kamerada bir şey yapmaz.",
                                reloads: false,
                                run: { _ = m.focusBackCameraAtCenter() })
                      ]),

                .init(title: "Bekleme → görüşme akışı",
                      note: "Sırayla uygulayın; her adım socket'ten gelen aksiyonun aynısıdır.",
                      controls: [
                        .action(title: ".updateQueue — sırada 2. kişi",
                                note: "Bekleme ekranındaki sıra ve tahmini süre güncellenir.",
                                reloads: false,
                                run: { ShowcaseSocketDriver.send(.updateQueue("2", "4")) }),
                        .action(title: ".incomingCall — çağrı çalıyor",
                                note: "Çalma ekranı açılır; zil ayarları burada devreye girer.",
                                reloads: false,
                                run: { ShowcaseSocketDriver.send(.incomingCall) }),
                        .action(title: ".startTransfer — görüşme bağlandı",
                                note: "Kameralı görüşme ekranına geçer. Backend olmadığı için \"Yanıtla\" butonu gerçek çağrı kuramaz; geçişi bu adım yapar.",
                                reloads: false,
                                run: { ShowcaseSocketDriver.send(.startTransfer) }),
                        .action(title: ".comingSms — SMS doğrulama",
                                note: "6 haneli kod ekranı açılır.",
                                reloads: false,
                                run: { ShowcaseSocketDriver.send(.comingSms) })
                      ],
                      isOrdered: true),

                .init(title: "Görüşme içi bildirimler",
                      note: "Görüşme bağlandıktan sonra anlamlıdır.",
                      controls: [
                        .action(title: ".networkQuality(\"poor\") — hat zayıf",
                                note: "Bağlantı kalitesi göstergesi uyarıya geçer.",
                                reloads: false,
                                run: { ShowcaseSocketDriver.send(.networkQuality("poor")) }),
                        .action(title: ".networkQuality(\"good\") — hat iyi",
                                note: "Göstergeyi normale döndürür.",
                                reloads: false,
                                run: { ShowcaseSocketDriver.send(.networkQuality("good")) }),
                        .action(title: ".photoTaken — temsilci kare aldı",
                                note: "Ekranda kısa bildirim çıkar.",
                                reloads: false,
                                run: { ShowcaseSocketDriver.send(.photoTaken("Temsilci bir kare aldı")) }),
                        .action(title: ".disableEndCallButton",
                                note: "Görüşmeyi sonlandır butonu pasifleşir.",
                                reloads: false,
                                run: { ShowcaseSocketDriver.send(.disableEndCallButton) })
                      ]),

                .init(title: "Bitiş",
                      note: "Görüşmenin karar verilmeden kapandığı durum.",
                      controls: [
                        .action(title: ".endCall — temsilci düştü",
                                note: "Görüşme biter, oturum sonucu beklenmez.",
                                reloads: false,
                                run: { ShowcaseSocketDriver.send(.endCall) })
                      ])

                // Listede OLMAYAN socket aksiyonları ve nedenleri:
                //   • `.missedCall` / `.imOffline` — ayrı bir ekranı yok, yalnız bekleme
                //     durumuna döner; zaten bekleme ekranındayken görünür bir değişiklik
                //     olmaz. Cevapsız çağrının SONUCU "Teşekkür / Sonuç" kartında
                //     "Cevapsız" varyantıdır.
                //   • `.approveSms(_)` — görüşme ViewModel'inde karşılığı yok (no-op).
                //   • `.openCardCircle` / `.closeCardCircle` / `.openWarningCircle` /
                //     `.closeWarningCircle` — SDK bunları `IdentifyListenerDelegate`'e
                //     iletiyor (host kendi çerçevesini çizsin diye); v3'ün HAZIR görüşme
                //     ekranında karşılığı yok, bu yüzden burada bir şey göstermezler.
                //   • `.terminateCall(_, _)` — karar taşımayan sebep/statü `enterReconnect`
                //     ile uygulamanın kendi bağlantı koptu ekranını tam ekran açıyor ve
                //     showcase kilitleniyor; karar taşıyan hâli SDK'yı kapatıp ThankYou'ya
                //     yönlendiriyor, showcase akış yönlendiricisi barındırmadığı için ekranda
                //     bir şey görünmüyor. Sonuç ekranları "Teşekkür / Sonuç" kartındadır.
                //   • `.connectionErr` — yeniden bağlanma ekranını tam ekran açıyor, tek
                //     çıkışı gerçek oturum isteyen "Yeniden Bağlan" butonu. Tasarımı
                //     "Bağlantı Koptu" kartından görülebilir.
            ]

        // MARK: Hazırlık
        case "prepare":
            return [
                .init(title: "Bağlantı hızı testi",
                      note: "Görüşme öncesi ölçüm adımı.",
                      controls: [
                        .flag(title: "needSpeedTest",
                              note: "Açıkken hazırlık ekranı hız testi çalıştırır; backend olmadan ölçüm tamamlanmaz.",
                              get: { m.needSpeedTest ?? false }, set: { m.needSpeedTest = $0 })
                      ])
            ]

        // MARK: Kimlik (OCR)
        case "idCard":
            return [
                .init(title: "Ekran modu",
                      note: "Kimlik modülünün hangi ekranla açılacağı; değişince ekran yeniden kurulur.",
                      controls: [
                        .flag(title: "Tek ekran tarama",
                              note: "Açıkken ön + arka yüz tek tam ekranda sırayla çekilir (IdCardSingleScreenCustomView). Oturum yoksa her çekim dummy onayla geçer; ret olursa 2 sn sonra aynı yüz tekrar çekilir.",
                              get: { CustomScreens.isIdCardSingleScreenEnabled },
                              set: { UserDefaults.standard.set($0, forKey: CustomScreens.idCardSingleScreenKey) })
                      ]),

                .init(title: "İzin verilen belge türleri",
                      note: "Seçim ekranındaki seçenekleri backend belirler.",
                      controls: [
                        .action(title: "Kimlik + pasaport + eski tip",
                                note: "Üç seçenek birlikte görünür.",
                                run: { m.allowedCardType = [.idCard, .passport, .oldSchool] }),
                        .action(title: "Yalnız kimlik",
                                note: "Tek seçenek kalır.",
                                run: { m.allowedCardType = [.idCard]; m.selectedCardType = .idCard }),
                        .action(title: "Yalnız pasaport",
                                note: "Pasaport akışı: tek sayfa (MRZ'li yüz).",
                                run: { m.allowedCardType = [.passport]; m.selectedCardType = .passport })
                      ]),

                .init(title: "Hazırlık (belge türü) ekranı",
                      note: "Entegratör ayarı: SDKDocumentSelectionConfig.shared.idCard.",
                      controls: [
                        .flag(title: "showsScreen",
                              note: "Kapalıyken ekran hiç açılmaz; seçim modül açılır açılmaz sunucuya gider.",
                              get: { SDKDocumentSelectionConfig.shared.idCard.showsScreen },
                              set: { SDKDocumentSelectionConfig.shared.idCard.showsScreen = $0 }),
                        .flag(title: "speaksOnScreen",
                              note: "Yalnız bu ekranın sesli yönergesini kapatır; modülün diğer adımları okunmaya devam eder.",
                              get: { SDKDocumentSelectionConfig.shared.idCard.speaksOnScreen },
                              set: { SDKDocumentSelectionConfig.shared.idCard.speaksOnScreen = $0 }),
                        .flag(title: "autoSkipSingleOption",
                              note: "Tek seçenek kaldığında ekranı atlar.",
                              get: { SDKDocumentSelectionConfig.shared.idCard.autoSkipSingleOption },
                              set: { SDKDocumentSelectionConfig.shared.idCard.autoSkipSingleOption = $0 }),
                        .action(title: "options: kimlik + pasaport + eski tip",
                                note: "Varsayılan.",
                                run: { SDKDocumentSelectionConfig.shared.idCard.options = [.idCard, .passport, .oldSchool] }),
                        .action(title: "options: yalnız kimlik",
                                note: "Tek seçenek — autoSkipSingleOption açıksa ekran atlanır.",
                                run: { SDKDocumentSelectionConfig.shared.idCard.options = [.idCard] }),
                        .action(title: "options: yalnız pasaport",
                                note: "Tek seçenek — autoSkipSingleOption açıksa ekran atlanır.",
                                run: { SDKDocumentSelectionConfig.shared.idCard.options = [.passport] })
                      ]),

                .init(title: "OCR deneme hakkı",
                      note: "Hak bitince modülün uyarı ve çıkış davranışı değişir.",
                      controls: [
                        .action(title: "5 hak (normal)",
                                note: "Olağan durum.",
                                run: { m.ocrComparisonCount = 5 }),
                        .action(title: "0 hak (tükendi)",
                                note: "Hak tükenmiş senaryosu.",
                                run: { m.ocrComparisonCount = 0 })
                      ]),

                .init(title: "Yönerge satırı",
                      note: "ScannerConfiguration.guidancePositionDefault. Çerçeve konumları yalnız sabit çerçevede çalışır.",
                      controls: [
                        .action(title: ".bottom (varsayılan)",
                                note: "Ekranın altında.",
                                run: { ScannerConfiguration.guidancePositionDefault = .bottom }),
                        .action(title: ".insideFrame",
                                note: "Çerçevenin ortasında, yarı saydam zeminde.",
                                run: { ScannerConfiguration.guidancePositionDefault = .insideFrame }),
                        .action(title: ".aboveFrame",
                                note: "Çerçevenin hemen üstünde.",
                                run: { ScannerConfiguration.guidancePositionDefault = .aboveFrame })
                      ]),

                .init(title: "Arka yüz okuması",
                      note: "SDKOcrConfig.shared.",
                      controls: [
                        .flag(title: "readsParentNames",
                              note: "Kapalıyken anne ve baba adı okunmaz, sunucuya boş gider; kart bu yüzden reddedilmez.",
                              get: { SDKOcrConfig.shared.readsParentNames },
                              set: { SDKOcrConfig.shared.readsParentNames = $0 })
                      ]),

                .init(title: "Fener",
                      note: "Tek ekran taramada düğme örnek uygulamanındır (externalTorchOn, onTorchAvailability).",
                      controls: [
                        .flag(title: "showsTorchButton",
                              note: "Kapalıyken kimlik ekranında fener düğmesi çıkmaz.",
                              get: { ScannerConfiguration.showsTorchButtonDefault },
                              set: { ScannerConfiguration.showsTorchButtonDefault = $0 }),
                        .flag(title: "autoTorch",
                              note: "Karanlıkta belge bulunamazsa fener yanar, kart kadraja girince söner. Kullanıcının kapattığı fener kendiliğinden yanmaz.",
                              get: { ScannerAutomation.default.autoTorch },
                              set: { ScannerAutomation.default.autoTorch = $0 }),
                        .action(title: "Eşik: ISO 1400, 4 sn (varsayılan)",
                                note: "autoTorchISO ve autoTorchDelay, ön ve arka yüz.",
                                run: { setAutoTorchThreshold(iso: 1400, delay: 4.0) }),
                        .action(title: "Eşik: ISO 900, 2 sn",
                                note: "Fener daha az karanlıkta ve daha erken yanar.",
                                run: { setAutoTorchThreshold(iso: 900, delay: 2.0) })
                      ]),

                .init(title: "Manuel Çek reddi",
                      note: "ScannerAutomation.default.manualCapturePolicy. Kare kontrolden geçmeyince düğmeye basışta ne olacağı.",
                      controls: [
                        .action(title: "Yönerge (varsayılan)",
                                note: "Kare alınmaz, yönerge çıkar.",
                                run: { setManualCapture { $0 = .default } }),
                        .action(title: "Kareyi al, okut",
                                note: ".captureAndValidate: kare okunur ve yüklenir, sonucu sunucu verir.",
                                run: { setManualCapture { $0.action = .captureAndValidate; $0.appliesTo = ManualCaptureRejection.allCases } }),
                        .action(title: "Başarısız bitir",
                                note: ".captureAndFail: hiçbir şey yüklenmez, sebebin hata mesajı çıkar.",
                                run: { setManualCapture { $0.action = .captureAndFail; $0.appliesTo = ManualCaptureRejection.allCases } }),
                        .action(title: "Yalnız ters yüzde başarısız bitir",
                                note: "appliesTo: [.wrongSide]. Öbür sebeplerde yönerge kalır.",
                                run: { setManualCapture { $0.action = .captureAndFail; $0.appliesTo = [.wrongSide] } }),
                        .action(title: "Eşik: 0 ret (varsayılan)",
                                note: "rejectsBeforeAction. İlk reddedilen basışta uygulanır.",
                                run: { setManualCapture { $0.rejectsBeforeAction = 0 } }),
                        .action(title: "Eşik: 2 ret",
                                note: "İlk iki basış yalnız yönerge gösterir, üçüncüde uygulanır.",
                                run: { setManualCapture { $0.rejectsBeforeAction = 2 } }),
                        .action(title: "Kartı çevirin: canlı (varsayılan)",
                                note: "wrongSideGuidance .live. Kamera öbür yüzü görünce.",
                                run: { setManualCapture { $0.wrongSideGuidance = .live } }),
                        .action(title: "Kartı çevirin: canlı ve basışta",
                                note: ".liveAndManualTap",
                                run: { setManualCapture { $0.wrongSideGuidance = .liveAndManualTap } }),
                        .action(title: "Kartı çevirin: yalnız basışta",
                                note: ".manualTap",
                                run: { setManualCapture { $0.wrongSideGuidance = .manualTap } }),
                        .action(title: "Kartı çevirin: kapalı",
                                note: ".off",
                                run: { setManualCapture { $0.wrongSideGuidance = .off } })
                      ]),
                limitGroup(.idCard),
            ]

        // MARK: Kimlik OVD (hologram)
        case "idCardOVD":
            return [
                .init(title: "Belge türü",
                      note: "Adım sayısını belirler.",
                      controls: [
                        .action(title: "Kimlik — 3 adım",
                                note: "Ön yüz → hologram → arka yüz.",
                                run: { m.selectedCardType = .idCard }),
                        .action(title: "Pasaport — 2 adım",
                                note: "Ön yüz → hologram; arka yüz adımı yoktur.",
                                run: { m.selectedCardType = .passport })
                      ]),

                .init(title: "Hazırlık (belge türü) ekranı",
                      note: "Entegratör ayarı: SDKDocumentSelectionConfig.shared.ovd. Ekran kapalıyken çekim konumu (Id Card OVD / Passport OVD) modül açılır açılmaz gider.",
                      controls: [
                        .flag(title: "showsScreen",
                              note: "Kapalıyken ekran hiç açılmaz, doğrudan çekime girilir.",
                              get: { SDKDocumentSelectionConfig.shared.ovd.showsScreen },
                              set: { SDKDocumentSelectionConfig.shared.ovd.showsScreen = $0 }),
                        .flag(title: "speaksOnScreen",
                              note: "Yalnız bu ekranın sesli yönergesini kapatır.",
                              get: { SDKDocumentSelectionConfig.shared.ovd.speaksOnScreen },
                              set: { SDKDocumentSelectionConfig.shared.ovd.speaksOnScreen = $0 }),
                        .flag(title: "autoSkipSingleOption",
                              note: "Tek seçenek kaldığında ekranı atlar.",
                              get: { SDKDocumentSelectionConfig.shared.ovd.autoSkipSingleOption },
                              set: { SDKDocumentSelectionConfig.shared.ovd.autoSkipSingleOption = $0 }),
                        .action(title: "options: kimlik + pasaport",
                                note: "Varsayılan.",
                                run: { SDKDocumentSelectionConfig.shared.ovd.options = [.idCard, .passport] }),
                        .action(title: "options: yalnız kimlik",
                                note: "Tek seçenek — autoSkipSingleOption açıksa ekran atlanır.",
                                run: { SDKDocumentSelectionConfig.shared.ovd.options = [.idCard] }),
                        .action(title: "options: yalnız pasaport",
                                note: "Tek seçenek — autoSkipSingleOption açıksa ekran atlanır.",
                                run: { SDKDocumentSelectionConfig.shared.ovd.options = [.passport] })
                      ]),
                limitGroup(.idcard_w_ovd),
            ]

        // MARK: NFC
        case "nfc":
            return [
                .init(title: "MRZ ön-doldurma",
                      note: "Çip okuma anahtarı bu üç alandan üretilir. Alana yazınca useKpsData açılır.",
                      controls: [
                        .text(title: "Seri no", note: "mrzDocNo", placeholder: "A12B34567", keyboard: .asciiCapable,
                              get: { m.mrzDocNo },
                              set: { m.mrzDocNo = Self.mrzValue($0); m.useKpsData = true }),
                        .text(title: "Doğum tarihi", note: "mrzBirthDay, YYMMDD", placeholder: "900101", keyboard: .numberPad,
                              get: { m.mrzBirthDay },
                              set: { m.mrzBirthDay = Self.mrzValue($0); m.useKpsData = true }),
                        .text(title: "Son geçerlilik", note: "mrzValidDate, YYMMDD", placeholder: "300101", keyboard: .numberPad,
                              get: { m.mrzValidDate },
                              set: { m.mrzValidDate = Self.mrzValue($0); m.useKpsData = true }),
                        .flag(title: "useKpsData",
                              note: "Açıkken alanlar hazır gelir, kullanıcı elle girmez.",
                              get: { m.useKpsData }, set: { m.useKpsData = $0 }),
                        .action(title: "Alanları doldur",
                                note: "Örnek veri: seri no A12B34567, doğum 900101, geçerlilik 300101.",
                                run: { m.mrzDocNo = "A12B34567"; m.mrzBirthDay = "900101"; m.mrzValidDate = "300101" }),
                        .action(title: "Alanları boşalt",
                                note: "Kullanıcının elle girdiği durum.",
                                run: { m.mrzDocNo = ""; m.mrzBirthDay = ""; m.mrzValidDate = "" })
                      ]),

                .init(title: "Çip doğrulaması",
                      note: "ICAO güvenlik adımları.",
                      controls: [
                        .flag(title: "performChipAuthentication",
                              note: "Chip Authentication (DG14) denenir; çipte yoksa atlanır.",
                              get: { m.performChipAuthentication }, set: { m.performChipAuthentication = $0 })
                      ]),

                .init(title: "Kart koparsa",
                      note: "nfcCardReturnTimeout: kart çekilince geri konması için beklenen süre. Süre dolunca okuma hatayla biter.",
                      controls: [
                        .action(title: "10 sn (varsayılan)",
                                note: "Kart 10 sn içinde geri konmazsa deneme hakkından düşer.",
                                run: { m.nfcCardReturnTimeout = 10 }),
                        .action(title: "nil (süre yok)",
                                note: "Okumayı yalnız iOS'un oturum sınırı keser.",
                                run: { m.nfcCardReturnTimeout = nil })
                      ]),

                .init(title: "NFC deneme hakkı",
                      note: "Hak bitince modül akıştan çıkar.",
                      controls: [
                        .action(title: "5 hak (normal)",
                                note: "Olağan durum.",
                                run: { m.nfcComparisonCount = 5 }),
                        .action(title: "0 hak (tükendi)",
                                note: "Hak tükenmiş senaryosu.",
                                run: { m.nfcComparisonCount = 0 })
                      ]),
                limitGroup(.nfc),
                .init(title: "Anahtar düzeltme",
                      note: "SDKAttemptLimits.shared.nfcKeyEntry: çip okunamazsa kaç hatadan sonra MRZ düzeltme ekranı açılır.",
                      controls: [
                        .action(title: "3 hata (varsayılan)",
                                note: "Üçüncü hatada ekran açılır.",
                                run: { SDKAttemptLimits.shared.nfcKeyEntry = .manual(3) }),
                        .action(title: "1 hata",
                                note: "İlk hatada ekran açılır.",
                                run: { SDKAttemptLimits.shared.nfcKeyEntry = .manual(1) })
                      ]),
            ]

        // MARK: Selfie
        case "selfie":
            return [
                .init(title: "Doğrulama rolü",
                      note: "Selfie'nin kimlik fotoğrafıyla karşılaştırılıp karşılaştırılmadığı.",
                      controls: [
                        .flag(title: "isSelfieIdent",
                              note: "Açıkken selfie bir doğrulama adımı sayılır.",
                              get: { m.isSelfieIdent }, set: { m.isSelfieIdent = $0 })
                      ]),

                .init(title: "Karşılaştırma hakkı",
                      note: "Hak bitince modülün davranışı değişir.",
                      controls: [
                        .action(title: "5 hak (normal)",
                                note: "Olağan durum.",
                                run: { m.selfieComparisonCount = 5 }),
                        .action(title: "0 hak (tükendi)",
                                note: "Hak tükenmiş senaryosu.",
                                run: { m.selfieComparisonCount = 0 })
                      ]),
                limitGroup(.selfie),
                multipleFacesGroup(.selfie, note: "SDKFaceConfig.shared.setMultipleFaces(_:for: .selfie). Varsayılan: uyar. Arkadaki küçük yüzler sayılmaz."),
            ]

        // MARK: Canlılık
        case "liveness":
            return [
                .init(title: "Kayıt ve rapor",
                      note: "Backend oturum açılışında ikisini ayrı ayrı açar.",
                      controls: [
                        .flag(title: "liveness_recording",
                              note: "Adımlar boyunca ekran kaydı (ReplayKit) alınır ve sonunda yüklenir.",
                              get: { m.livenessRecordingEnabled }, set: { m.livenessRecordingEnabled = $0 }),
                        .flag(title: "liveness_report",
                              note: "Sunucuya ek canlılık raporu gönderilir.",
                              get: { m.livenessReportEnabled }, set: { m.livenessReportEnabled = $0 })
                      ]),

                .init(title: "Adım kuralları",
                      note: "SDKLivenessRules.default. Süre yalnız yüz takibi açıkken işler; hata ya da yükleme sırasında durur.",
                      controls: [
                        .action(title: "Adım süresi 10 sn (varsayılan)",
                                note: "Hareket 10 sn içinde yapılmazsa hata gösterilir.",
                                run: { SDKLivenessRules.default.stepTimeout = 10 }),
                        .action(title: "Adım süresi 5 sn",
                                note: "Daha kısa bekleme.",
                                run: { SDKLivenessRules.default.stepTimeout = 5 }),
                        .action(title: "Adım süresi kapalı",
                                note: "Süre sınırı yok.",
                                run: { SDKLivenessRules.default.stepTimeout = nil }),
                        .flag(title: "Yanlış hareket denetimi",
                              note: "İstenen yerine başka bir hareket yapılırsa hata gösterilir. Göz kırpma sayılmaz.",
                              get: { SDKLivenessRules.default.wrongActionCheck },
                              set: { SDKLivenessRules.default.wrongActionCheck = $0 }),
                        .flag(title: "Adımlar arası bekleme",
                              note: "Kare çekildikten sonra sıradaki komut nextStepDelay (varsayılan 1 sn) sonra gelir, bu sırada \"Lütfen bekleyin\" yazar. Kapalıyken komut yükleme bitince gelir.",
                              get: { SDKLivenessRules.default.nextStepWait },
                              set: { SDKLivenessRules.default.nextStepWait = $0 }),
                        .flag(title: "Beklemede onay işareti",
                              note: "SDKTheme.shared.capture.showsLivenessStepDoneIcon. Görseli SDKIconKey.livenessStepDone, rengi livenessStepDoneColor.",
                              get: { SDKTheme.shared.capture.showsLivenessStepDoneIcon ?? true },
                              set: { SDKTheme.shared.capture.showsLivenessStepDoneIcon = $0 }),
                        .action(title: "Adım hatası hakkı: 3 (varsayılan)",
                                note: "SDKAttemptLimits.shared.livenessStepFailure. Süre aşımı ve yanlış hareket adımın hakkından düşer; her adım hakkı baştan alır.",
                                run: { SDKAttemptLimits.shared.livenessStepFailure = .manual(3) }),
                        .action(title: "Adım hatası hakkı: 1",
                                note: "İlk hatada hak biter; modül hak kuralına göre atlanır ya da akış biter.",
                                run: { SDKAttemptLimits.shared.livenessStepFailure = .manual(1) })
                      ]),
                limitGroup(.livenessDetection),
                multipleFacesGroup(.livenessDetection, note: "SDKFaceConfig.shared.setMultipleFaces(_:for: .livenessDetection). Varsayılan: kapalı. TrueDepth kamera ister."),

                // Adım seti (göz kırpma, gülümseme, baş çevirme…) modülün kendi
                // ViewModel'indeki `allow*` alanlarından gelir ve sunucunun gönderdiği
                // `RoomResponse.data?.liveness` dizisiyle kurulur; showcase o örneğe erişemez.
            ]

        // MARK: Canlılıkla selfie
        case "selfieWithLiveness":
            return [
                .init(title: "Doğrulama rolü",
                      note: "Birleşik ekranın doğrulama adımı sayılıp sayılmadığı.",
                      controls: [
                        .flag(title: "isSelfieIdent",
                              note: "Açıkken selfie bir doğrulama adımı sayılır.",
                              get: { m.isSelfieIdent }, set: { m.isSelfieIdent = $0 })
                      ]),

                .init(title: "Karşılaştırma hakkı",
                      note: "Hak bitince modülün davranışı değişir.",
                      controls: [
                        .action(title: "5 hak (normal)",
                                note: "Olağan durum.",
                                run: { m.selfieComparisonCount = 5 }),
                        .action(title: "0 hak (tükendi)",
                                note: "Hak tükenmiş senaryosu.",
                                run: { m.selfieComparisonCount = 0 })
                      ]),
                limitGroup(.selfieWithLiveness),
                multipleFacesGroup(.selfieWithLiveness, note: "SDKFaceConfig.shared.setMultipleFaces(_:for: .selfieWithLiveness). Varsayılan: uyar."),
            ]

        // MARK: Video kayıt
        case "videoRecorder":
            return [
                .init(title: "Sesli okuma doğrulaması",
                      note: "Açıkken kullanıcı ekrandaki cümleyi okur, konuşma sunucuda doğrulanır.",
                      controls: [
                        .flag(title: "video_record_speech",
                              note: "Doğrulamayı açar; kapalıyken yalnız video kaydedilir.",
                              get: { m.videoRecordSpeechEnabled }, set: { m.videoRecordSpeechEnabled = $0 }),
                        .action(title: "Metin: kısa",
                                note: "Tek satırlık cümle.",
                                run: { m.videoRecordReadText = "Kimliğimi onaylıyorum" }),
                        .action(title: "Metin: uzun",
                                note: "Metin alanının kaydırmalı hâli.",
                                run: { m.videoRecordReadText = "Kendi rızamla, uzaktan kimlik tespiti yapılmasını kabul ediyorum ve verdiğim bilgilerin doğru olduğunu beyan ediyorum." })
                      ]),

                .init(title: "Kayıt süresi",
                      note: "Sunucudan milisaniye olarak gelir.",
                      controls: [
                        .action(title: "5 saniye",
                                note: "Kısa kayıt penceresi.",
                                run: { m.videoRecordDurationSeconds = 5 }),
                        .action(title: "15 saniye",
                                note: "Uzun kayıt penceresi.",
                                run: { m.videoRecordDurationSeconds = 15 })
                      ]),
            ]

        // MARK: Konuşma tanıma
        case "speech":
            return [
                .init(title: "Okunacak cümle",
                      note: "Sunucu `speech_expected_sentence` ile gönderir.",
                      controls: [
                        .action(title: "Kısa cümle",
                                note: "Tek satır.",
                                run: { m.speechExpectedSentence = "Bugün hava çok güzel" }),
                        .action(title: "Uzun cümle",
                                note: "Çok satırlı yerleşim.",
                                run: { m.speechExpectedSentence = "Bugün hava çok güzel ve kimliğimi kendi rızamla onaylıyorum, verdiğim bilgiler doğrudur" }),
                        .action(title: "Boş cümle",
                                note: "Sunucu cümle göndermediğinde ekranın davranışı.",
                                run: { m.speechExpectedSentence = "" })
                      ]),
            ]

        // MARK: İşaret dili
        case "signLang":
            return [
                .init(title: "Tercih ekranı",
                      note: "Gerçek akışta bu ekran görüşme başında tam ekran sunulur.",
                      controls: [
                        .flag(title: "signLangSupport",
                              note: "Sunucu işaret dili desteği istediğinde açıktır; kullanıcının seçimi \"Devam\" ile kaydedilir.",
                              get: { m.connectToSignLang }, set: { m.connectToSignLang = $0 })
                      ])
            ]

        default:
            return []
        }
    }

    // MARK: Ortak gruplar

    /// Entegratörün karşılaştırma hakkı ve hak bitince kuralı.
    private static func limitGroup(_ module: SdkModules) -> ShowcaseScenarioGroup {
        let limits = SDKAttemptLimits.shared
        return .init(title: "Hak kuralı (entegratör)",
                     note: "SDKAttemptLimits.shared.set(_:for:). Sunucunun hak sayısı ve atlama kuralı yerine geçer.",
                     controls: [
                        .action(title: "Sunucu değeri (varsayılan)",
                                note: "Hak ve atlama kuralı oturumdan gelir.",
                                run: { limits.set(SDKModuleLimits(), for: module) }),
                        .action(title: "2 hak, bitince atla",
                                note: "Hak bitince modül atlanır, akış sürer.",
                                run: { limits.set(SDKModuleLimits(comparison: .manual(2), onExhausted: .skip), for: module) }),
                        .action(title: "2 hak, bitince bitir",
                                note: "Hak bitince akış başarısız biter.",
                                run: { limits.set(SDKModuleLimits(comparison: .manual(2), onExhausted: .fail), for: module) })
                     ])
    }

    /// MRZ alanına yazılan değer: boşluksuz, büyük harf (çip anahtarı MRZ'deki gibi okunur).
    static func mrzValue(_ raw: String) -> String {
        raw.filter { !$0.isWhitespace }.uppercased()
    }

    /// Otomatik fenerin eşikleri. Arka yüz kendi zamanlama ayarını kullandığı için ikisi birlikte yazılır.
    private static func setAutoTorchThreshold(iso: Float, delay: TimeInterval) {
        ScannerTimingConfig.default.autoTorchISO = iso
        ScannerTimingConfig.default.autoTorchDelay = delay
        ScannerTimingConfig.idBack.autoTorchISO = iso
        ScannerTimingConfig.idBack.autoTorchDelay = delay
    }

    /// Manuel Çek reddinin politikası; bütün tarayıcılara, SDK'nın kimlik ekranı dahil, uygulanır.
    private static func setManualCapture(_ change: (inout ManualCapturePolicy) -> Void) {
        change(&ScannerAutomation.default.manualCapturePolicy)
    }

    /// Kadrajda birden fazla yüz görülünce yapılacak iş.
    private static func multipleFacesGroup(_ module: SdkModules, note: String) -> ShowcaseScenarioGroup {
        let faces = SDKFaceConfig.shared
        return .init(title: "Çoklu yüz",
                     note: note,
                     controls: [
                        .action(title: "Kapalı",
                                note: "Denetim yok; en büyük yüz kullanılır.",
                                run: { faces.setMultipleFaces(.off, for: module) }),
                        .action(title: "Uyar",
                                note: "Uyarı çıkar, çekim tek yüz kalana kadar bekler.",
                                run: { faces.setMultipleFaces(.warn, for: module) }),
                        .action(title: "Hata",
                                note: "Yüzler 1,5 sn kadrajda kalırsa hata gösterilir ve haktan düşer.",
                                run: { faces.setMultipleFaces(.fail, for: module) })
                     ])
    }
}

// MARK: - Görüntülü görüşme sarmalayıcısı

/// Görüşme modülü. Senaryo kalıntısını (kopma ekranı) çıkışta temizler.
struct CallScreenShowcaseView: View {

    var body: some View {
        SDKCallScreenView()
            .onDisappear { ShowcaseSocketDriver.recoverConnection() }
    }
}
