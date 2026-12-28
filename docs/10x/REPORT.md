# 10x raporu

Branch `opus-10x`, başlangıç `744bcd9` (0.2.0). Plan ve durumlar: [PLAN.md](PLAN.md).

Aynı ürün: AW620M için native menu bar app'i. Merkezde yine mouse'un çizimi var, accent yine mouse'un
ışığından geliyor, UI dili yine İngilizce. Değişen, etrafındaki her şey.

> Bütün doğrulama demo modunda, yani bellekteki sahte mouse ile yapıldı. Dongle bu Mac'e takılı değildi.
> Gerçek mouse'a hiçbir şey yazılmadı. Senin `~/Library/Application Support/AW620M` dosyalarına ve
> `build/AW620M.app` kopyana dokunulmadı.

## Before ve after

| Ekran | Before | After |
|---|---|---|
| DPI | ![](before/dpi.png) | ![](after/dpi.jpg) |
| Lighting | ![](before/lighting.png) | ![](after/lighting.jpg) |
| Buttons | ![](before/buttons.png) | ![](after/buttons.jpg) |
| Apps | ![](before/apps.png) | ![](after/apps.jpg) |
| Mouse | ![](before/mouse.png) | ![](after/mouse.jpg) |
| Light mode | ![](before/lighting-light-mode.png) | ![](after/lighting-light-mode.jpg) |
| Mouse uyurken | ![](before/mouse-asleep.png) | ![](after/mouse-asleep.jpg) |
| Popover | ![](before/popover.png) | ![](after/popover.jpg) |

Yeni ekranlar ve state'ler: [General](after/general.jpg), [Keyboard kısayolları](after/buttons-keyboard.jpg),
[app kuralları](after/apps-with-rules.jpg), [uygulanmamış edit](after/edits.jpg),
[profiliyle bekleyen edit](after/edits-wait-with-their-profile.jpg), [Saved onayı](after/saved.jpg),
[mouse yok](after/no-mouse.jpg), [permission yok](after/permission.jpg), [ekrandaki not](after/note-dpi.jpg),
[Increase Contrast ve Reduce Transparency](after/increased-contrast.jpg).

After görselleri yeni demo profillerini gösteriyor. Altı tab, Keyboard grubu ve popover, final kodun açık
ekrandaki gerçek hali. Diğer görseller ekran kilitliyken alındı; onlarda pencerenin aktif görünümü bir test
driver'ı ile taklit edildi.

| Ölçüm | Before | After |
|---|---|---|
| Quit süresi | 1,67 sn | 0,04 sn |
| Pencerenin açılış boyutu | 940×708 (hep minimum) | 1060×740, sonra son boyut |
| Açılışta focus | DPI stage 1 ya da hex alanı | hiçbir field |
| Test sayısı | 117 | 174 |
| CPU, pencere ya da popover görünmüyorken | ölçülmedi | %0,1 ve altı |
| CPU, görünür ve ışık hareketli (release build) | ölçülmedi | %6 ile %8 |

## Eklenen feature'lar

- **Undo ve redo** (⌘Z, ⇧⌘Z). Revert ve import da geri alınabiliyor. Slider sürüklemesi tek adım.
- **Edit'ler kaybolmuyor.** Uygulanmamış edit profiliyle birlikte bekliyor, dock'ta bir nokta gösteriyor, app yeniden açılınca da duruyor. "Önce uygulayayım mı?" dialog'una gerek kalmadı.
- **Profil dosyaları** (`.aw620m`): tek profil paylaşma, beş profilin yedeği, drag and drop, çift tıklama.
- **Kendi look'ların:** kaydet, yeniden adlandır, sil.
- **Global shortcut** ⌃⌥1…5 (varsayılan kapalı, permission istemez).
- **Linkler:** `aw620m://profile/2`, `profile/next`, `dpi/3`, `settings/lighting`. Mouse uyurken istenen profil, mouse uyanınca geliyor.
- **General tab'ı:** menu bar'da ne görüneceği, uyarılar, shortcut, launch at login, yedek, diagnostics.
- **Batarya:** 3 gün, 2 hafta ya da 30 günlük grafik, günlük tüketim, son şarj. %20 ve altı menu bar'da her zaman görünür.
- **Buttons:** dört grup, 24 hazır shortcut, "Reset All Buttons", okunamayan yabancı macro için "Unknown macro".
- **DPI:** klavye ile ayar, yanlış sıradaki stage'ler için "Sort".
- **Gerçek bir macOS penceresi:** açıkken Dock icon'u, ⌘Tab ve tam menüler (⌘S Apply, ⌥⌘1…6 bölümler). App ikinci kez açılınca pencere geliyor; bu, icon notch'un arkasında kaldığında gerekli.
- **Bağlantı durumları:** her durum için ne olduğunu ve ne yapılacağını söyleyen tek bir notice.

## Düzeltilen bug'lar

1. Okunamayan `settings.json` default'larla eziliyordu. Artık adı değiştirilip saklanıyor ve sana söyleniyor.
2. Popover'dan ya da mouse tuşuyla profil değişince uygulanmamış edit'ler sessizce siliniyordu.
3. Quit, main thread deadlock'u yüzünden her seferinde 1 saniye bekliyordu.
4. Pencere açılınca basılan ilk tuş DPI'ı ya da rengi değiştiriyordu.
5. Pencere hep minimum boyutta açılıyordu.
6. Beşten az DPI stage içeren bir dosya app'i crash ettiriyordu. Çok büyük sayılar da overflow yapıyordu.
7. Mouse uyuyunca arka plandaki okuma kalıcı bir kırmızı error bırakıyordu. Error metinleri hamdı.
8. Yabancı bir macro taşıyan tuş "factory" görünüyordu ve "Reset" hiçbir şey yazmıyordu.
9. Mouse uyurken bir tuşu factory'ye döndürmek, mouse uyanınca kayboluyordu.
10. Popover'ın animasyonu yalnızca `onDisappear`'a güveniyordu. Artık window occlusion state'ine bağlı.
11. App açılırken öndeki app'in kuralı uygulanmıyordu. Mac uyanınca durum hemen okunuyor.

Bağımsız review'da bulunan ve düzeltilenler. "Eski" olanlar 0.2.0'da da vardı.

12. Profil geçişi sürerken başka app'e geçmek geçişi yarıda kesiyordu; mouse oyunun profilinde kalıyordu (eski).
13. Yarıda kalan bir Apply'dan sonra Revert, mouse'taki yeni değerleri bırakıyordu; sonra bunlar profile geri yazılıyordu (eski).
14. Factory reset sırasında gelen bir status report eski profili mouse'a geri yazabiliyordu (eski).
15. Geçiş sırasında seçilen renk diğer slot'a yazılıyordu (eski).
16. Mouse uyurken seçilen DPI stage, ilk status report'ta kayboluyordu (eski).
17. Pencere, açıldıktan sonraki 400 ms içinde kapatılırsa geri geliyordu (eski).
18. Kısa duraklamalarla sürüklenen slider "CancellationError" gösteriyordu.
19. Apply'dan sonra yapılan Undo, tuşu mouse'ta geri almıyordu.
20. Art arda istenen profillerden sonuncusu kayboluyordu ya da 30 saniye gecikiyordu.
21. Global shortcut'ı başka bir app kullanıyorsa bu fark edilmiyordu.
22. Yedek dosyası, "Copy to all profiles" sonrası eski tuşları içerebiliyordu.
23. Mesajlar yanlış zamanda kayboluyor ya da gereğinden uzun kalıyordu.

## Alınan kararlar

PLAN.md'deki kararlara ek olarak:

- **Automation edit'leri beklemiyor.** Bu, eski davranışın bilinçli bir değişikliği. Apply'a basmayı unutmak artık automation'ı durdurmuyor.
- **Accent contrast'ı 3:1'den 4,5:1'e çıktı**, çünkü accent küçük metinde de kullanılıyor. Light mode'da renkler bu yüzden daha koyu.
- **Import, Apply'a kadar mouse'a tuş ya da DPI yazmıyor.** Dosyadaki profil önce edit olarak geliyor. Işık, her ışık edit'i gibi hemen görünüyor.
- **Sol tuş hiçbir yoldan değiştirilemiyor.** Paylaşılan bir dosya onu kapatamaz; `MouseDevice.apply` da yazmaz.
- **Quit artık cihazı beklemiyor.** HID handle'ını macOS process ile birlikte kapatıyor.
- **Linkler ayar değiştiremez ve silemez**, çünkü her web sayfası bir link açabilir.

## Nasıl doğrulandı

- `scripts/check.sh`: style, build ve 174 test.
- Ekran kilitliyken demo app, test process'ine giren bir driver ile sürüldü: gerçek `NSEvent` tıklama, sürükleme ve tuşları, ardından accessibility ağacı ve `screencapture` ile kontrol. Driver repo'da değil.
- Ayrı bundle ID'li bir test bundle'ı ile linkler, dosya açma ve ikinci açılış denendi.
- Gerçek transport, boş bir home klasörü ile ve mouse olmadan çalıştırıldı (ilk açılış).
- Üç düzeltme bilerek bozuldu ve test'lerin bunu yakaladığı görüldü.

### Son tur

28 Aralık'ta, ekran açıkken, `e476e9c` commit'inden alınan release build üzerinde tek seferde yapıldı. Bu
commit koda dokunan son commit. App ayrı bir bundle ID ile açıldı ve dışarıdan, macOS Accessibility API'si,
gerçek tıklama ve gerçek tuşlarla kullanıldı. İçine hiçbir şey enjekte edilmedi.

| Adım | Sonuç |
|---|---|
| Popover'ı menu bar'dan tıklayarak açma, iki kez profil seçme, Settings… | çalışıyor |
| Pencere, Dock icon'u, altı bölümün hepsi | çalışıyor |
| DPI stage seçme, slider, ⌘Z, polling rate, ⌘S | çalışıyor |
| Işık: bölge, effect, renk, hız, look kaydetme | çalışıyor |
| Edit varken profil değiştirme, geri dönme, Revert | çalışıyor |
| Tuşa media ve keyboard atama, Apply, factory'ye dönme, ⌘Z | çalışıyor |
| Launch at login'i açma ve kapatma | çalışıyor, geride kayıt kalmadı |
| Edit varken ⌘W, yeniden açma, ⌘Q, yeniden başlatma | edit geri geliyor |
| Popover'dan Quit | çalışıyor |

Turdan hemen önce, aynı koda yakın bir build'de ayrıca şunlar denendi: gerçek ⌃⌥3 basışı (profil değişti, not
göründü) ve popover kapalıyken CPU (%0,0).

**Tur bir bug buldu ve düzeltildi:** ⌘W pencereyi kapatmıyordu. File menüsündeki "Close" öğesi bu branch'te
yanlışlıkla kaybolmuştu.

Yedek geri yükleme, yanlış dosya, kural silme, tuşları bütün profillere kopyalama, factory reset ve "Try again"
bu turda tekrarlanmadı. Onlar `fe7b8a1` üzerinde test driver'ı ile denendi.

## Bilinen eksikler

- Lift-off distance, endurance mode ve motion detection yazılmıyor. Komutları yalnızca `decompiled`, gerçek mouse'ta denenmedi. Lift-off değeri Mouse tab'ındaki Details'te okunabiliyor.
- App Intents yok, çünkü SwiftPM build'i metadata'sını üretmiyor. Linkler Shortcuts'taki "Open URLs" ile çalışıyor.
- Menu bar'ın dolu olduğu için item, macOS 27'nin "Show Hidden Menu Bar Items" okunun arkasında kalıyor. App'i ikinci kez açmak pencereyi getiriyor.
- Popover bir tıklamayla açılıyor, ama Accessibility'nin "press" action'ı ile açılmıyor. 0.2.0'da da böyle; SwiftUI `MenuBarExtra` böyle davranıyor. VoiceOver kullanan biri pencereyi app'i ikinci kez açarak getirebilir.
- UI yalnızca İngilizce. Ürünün dili korundu.
- Otomatik UI test'i yok. Test'ler model ve coordinator düzeyinde; ekranlar bu turda script ile sürülüp gözle kontrol edildi.
- `ab84ce0`, `4c2662d`, `ca79a9b`, `b6380ce`, `df4c3c6` ve `d762bed` konuya göre ayrıldı, ama tek başlarına build olmuyor. `git bisect` yaparken `git bisect skip` ile geç.
- Version numarası 0.2.0 olarak kaldı.

## Elle test etmen gerekenler

1. **Gerçek mouse ile:** `docs/verification-checklist.md` §7. Önce şunlar: Apply, profil geçişi, ⌘Z ile rengin mouse'ta geri dönmesi, uyku ve uyanma. Bu, tek önemli eksik.
2. **Input Monitoring:** ad-hoc imzalı yeni build macOS'ta yeniden izin ister. `AW620M_SIGN_IDENTITY=auto scripts/run.sh` bunu önler.
3. **Dosya panelleri:** Export ve Import panellerini bir kez kullan. İçerik ve sorular doğrulandı, sistem panelinin kendisi doğrulanmadı.
4. **VoiceOver ile bir tur.** Label'lar, roller ve değerler accessibility ağacında kontrol edildi, sesli okuma dinlenmedi.

## Denemek için

```sh
git switch opus-10x
scripts/check.sh                               # style, build, test
swift run AW620M --demo --show-settings        # mouse olmadan
scripts/run.sh                                 # gerçek app; build/AW620M.app'i yeniler
```
