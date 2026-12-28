# 10x planı

Branch: `opus-10x`, başlangıç noktası `744bcd9` (0.2.0). Tarih: 27 Aralık 2026.

Ürün aynı kalıyor: AW620M için native bir macOS menu bar app'i. Merkezinde mouse'un kendi çizimi var,
accent rengi mouse'un ışığından geliyor, UI dili İngilizce. Hedef, aynı ürünün çok daha iyi hali.

## Başlangıçtaki durum

- Build temiz, 117 test geçiyor, lint yok.
- Dongle bu Mac'e takılı değil. Bütün doğrulama `--demo` (in-memory mouse) ile yapılıyor.
- Ekranların ilk hali: `docs/10x/before/`.

1–40 arasındaki maddeler uygulandı ve final kod baştan sona gezildi (☑). 41, yani gerçek mouse ile
doğrulama, yapılamadı; nedeni maddede yazıyor. Sonuçlar ve kalan elle test'ler:
[REPORT.md](REPORT.md).

"Kanıt" sütunu, sorunun nasıl görüldüğünü söyler: **çalıştırıldı** (app üzerinde tekrarlandı) ya da **kod**.

## P0: veri kaybı ve bug'lar

| # | Sorun | Kanıt | Çözüm | Durum |
|---|---|---|---|---|
| 1 | Okunamayan `settings.json` (bozuk ya da daha yeni bir version'dan) açılışta default'larla ezilir. Işık ve tuş atamaları mouse'tan geri okunamadığı için tek kopya kaybolur. | çalıştırıldı | Dosyayı üzerine yazmadan önce yedekle, kullanıcıya söyle. `preferences.json` için de aynısı. | ☑ |
| 2 | Uygulanmamış edit'ler sessizce kaybolur: popover'dan profil seçince, mouse'taki "Next/Previous profile" tuşuyla, app kapanınca. | kod | Edit'ler profiliyle birlikte saklansın (held edits), diske de yazılsın. Dialog'a gerek kalmaz. | ☑ |
| 3 | Quit her seferinde 1 sn donar: `applicationWillTerminate` main thread'i semaphore ile bekletir, `stop()` da MainActor ister. Cihaz da düzgün kapanmaz. | çalıştırıldı (1,67 sn) | İlk plan `.terminateLater` idi, ama o da takılabiliyordu. Quit artık yalnızca edit'leri kaydediyor ve beklemiyor (0,04 sn). | ☑ |
| 4 | Pencere açılınca focus bir text field'a düşer. İlk basılan tuş DPI stage 1'i ya da rengi değiştirir. | çalıştırıldı | Açılışta focus hiçbir field'da olmasın. | ☑ |
| 5 | Pencere hep minimum boyutta açılır; 1000×720 ve saklanan frame uygulanmaz. | çalıştırıldı (940×708) | `NSHostingController.sizingOptions`. | ☑ |
| 6 | Arka plandaki okuma, mouse uykuya dalınca kırmızı error gösterir ve error kalıcı olur. Metinler ham: `device rejected setDPI(...)`. | kod | Beklenen durumlar error değil; kalanlar için insan diliyle mesaj, ayrıntı `Logger`'a. | ☑ |
| 7 | Elle düzenlenmiş ya da bozuk bir dosyada beşten az DPI stage olursa app crash eder (`values[activeIndex]`). | kod | `Codable` girişinde doğrulama ve normalize. | ☑ |
| 8 | Popover kapandıktan sonra ışık animasyonu çalışmaya devam edebilir (`onDisappear`'a güveniyor). | kod | Animasyon window occlusion state'ine bağlandı. Ölçüldü: popover kapalıyken %0,0, ayar penceresi görünmüyorken %0,1 CPU. | ☑ |
| 9 | Çalışan app Finder'dan tekrar açılınca hiçbir şey olmaz. Notch menu bar item'ını gizlerse app'e ulaşılamaz. | kod | `applicationShouldHandleReopen` pencereyi açsın. | ☑ |
| 10 | Açılışta öndeki app'in kuralı uygulanmaz; Mac uykudan kalkınca durum 30 sn eski kalabilir. | kod | Başlangıçta frontmost app'i, wake'te durumu oku. | ☑ |

## P1: UI/UX ve visual design

| # | Zayıflık | Çözüm | Durum |
|---|---|---|---|
| 11 | Design token yok: spacing, radius, font ve süreler her dosyada elle yazılmış. Sistem segmented control'ü ile özel tile'lar farklı dillerde konuşuyor; Lighting'de iki segmented control üst üste. | `DesignSystem/`: token'lar, tab bar, segment bar, tile, keycap, status card, button style'lar. | ☑ |
| 12 | Bağlantı sorunları küçük gri bir satırda. Permission yokken pencerede yapılacak bir şey yok. | Stage üzerinde status card: dongle yok, mouse uyuyor, permission yok, interface meşgul, error. Her birinde tek ve doğru action. | ☑ |
| 13 | "Mouse" tab'ında batarya, app tercihleri, bağlantı ve factory reset karışık. | App tercihleri yeni "General" tab'ına. "Mouse" batarya ve cihaz için kalır. | ☑ |
| 14 | Buttons tab'ı uzun bir liste; seçili tuşun şu anki görevi üstte görünmez. | Seçili tuş başlığı + kategori (Mouse, Keyboard, Media, Profiles). | ☑ |
| 15 | Apps tab'ının empty state'i boş bir panel. | Açıklama, örnek ve ana action; app'i sürükleyip bırakma. | ☑ |
| 16 | Apply sonucu görünmez: bar kaybolur, "oldu mu?" sorusu kalır. | Kısa "Saved" onayı. | ☑ |
| 17 | Motion eksik: profil değişince ışık, barlar ve sayılar bir anda atlar. | Işıkta crossfade, barlarda ve sayılarda geçiş. Reduce Motion açıkken hepsi durur. | ☑ |
| 18 | Stage düz siyah; ışık sahneyi etkilemez. Dock'taki pasif isimlerin contrast'ı düşük. | Işığın renginde hafif ambient glow; isimler okunur contrast'ta. | ☑ |
| 19 | Popover: durum mesajları, düşük batarya ve edit durumu zayıf. | Aynı status card, batarya uyarısı, "Edited" işareti. | ☑ |

## P1: eksik feature'lar

| # | Feature | Neden | Durum |
|---|---|---|---|
| 20 | Undo / redo (⌘Z, ⇧⌘Z) | Renk ve tuş denemek geri alınabilir olmalı. Bugün yalnızca "hepsini geri al" var. | ☑ |
| 21 | Profil export / import (`.aw620m`) ve beş profilin yedeği | Işık ve tuşlar mouse'tan okunamaz; başka bir Mac'e taşımanın yolu yok. | ☑ |
| 22 | Kendi "look"larını kaydetme | Hazır altı look var, kullanıcınınki yok. | ☑ |
| 23 | Global shortcut ile profil değiştirme (⌃⌥1…5, opt-in) | Mouse tuşu harcamadan, her app'ten. Permission istemez. | ☑ |
| 24 | URL scheme `aw620m://` | Shortcuts, Raycast, Stream Deck ve script'ler için. | ☑ |
| 25 | Menu bar'da ne görüneceği seçimi (yalnız icon, batarya, batarya + DPI) | Menu bar'da yer dar. Batarya düşükken yüzde her durumda görünür. | ☑ |
| 26 | Batarya: günlük tüketim, son şarj, zaman aralığı seçimi | Grafik var, cevap yok. | ☑ |
| 27 | Daha çok hazır shortcut, "Reset all buttons", "Reset profile" | Sık istenenler elle kaydediliyor. | ☑ |
| 28 | Pencere açıkken Dock icon'u, ⌘Tab ve gerçek bir main menu | Accessory app penceresine ⌘Tab ile dönülemiyor. | ☑ |
| 29 | Diagnostics kopyalama | Public repo'da issue açan biri için. Serial number içermez. | ☑ |

## P2: accessibility, performance, code

| # | İş | Durum |
|---|---|---|
| 30 | Accessibility: fader'lar klavye ile, seçim ve durum trait'leri, overlay için VoiceOver announcement, Reduce Motion / Reduce Transparency / Increase Contrast. | ☑ |
| 31 | Performance: animasyonun CPU maliyetini ölç, görünmeyen her şeyi durdur. | ☑ |
| 32 | `DeviceCoordinator` (675 satır, altı sorumluluk) bölünsün; edit'ler tek bir giriş noktasından geçsin. | ☑ |
| 33 | Dead code: kullanılmayan public API'ler, tekrar eden `commands(for:)` dalları, üç ayrı debug yardımcısı. | ☑ |
| 34 | Test: edit geçmişi, held edits, import doğrulama, URL parsing, hata metinleri, dosya yedekleme, batarya istatistikleri. | ☑ |
| 35 | Lint: `swift-format` ayarı ve tek komutluk `scripts/check.sh` (lint + build + test). | ☑ |
| 36 | README, `architecture.md`, `verification-checklist.md` ve `docs/images` güncellensin. | ☑ |

## Çalışırken eklenen maddeler

| # | İş | Durum |
|---|---|---|
| 37 | Bağımsız bir code review yapıldı ve 12 davranış hatası buldu; hepsi düzeltildi. Onu regression test ile, ikisi app çalıştırılarak doğrulandı. | ☑ |
| 38 | Import edilen dosya güvenilmez girdi sayılıyor: sol tuş ataması atılıyor, büyük sayılar overflow yapmıyor. | ☑ |
| 39 | DPI fader'ları VoiceOver için gerçek slider; toggle'lar iki kez okunmuyor. | ☑ |
| 40 | ⌘W pencereyi kapatmıyordu (son turda bulundu). "Close Window" File menüsüne geri geldi. | ☑ |

## Yapılamayan

| # | İş | Neden | Durum |
|---|---|---|---|
| 41 | Değişiklikleri gerçek AW620M üzerinde doğrulamak | Fiziksel cihaza bağlı: dongle ve kablolu mouse bu Mac'te görünmüyor (27 Aralık'ta `ioreg`, 28 Aralık'ta `hidprobe list` ve `ioreg` ile bakıldı). Mouse'a giden komutların byte'ları değişmedi ve golden packet test'leri geçiyor. Adımlar `docs/verification-checklist.md` §7'de. | yapılamadı, Onur'a bağlı |

## Kararlar

- **Apply kalıyor.** Her yazma flash'a gidebilir (`docs/architecture.md`, "Sync policy"), o yüzden anında kaydetmeye geçilmedi.
- **Popover'da DPI seçici yok.** `43d7e4f` ile bilerek kaldırılmış; geri getirilmedi.
- **Doğrulanmamış komut gönderilmiyor.** Lift-off distance, endurance mode ve motion detection yalnızca `decompiled` durumda. README "yalnızca doğrulanan komutlar" diyor. Bu değerler yalnızca okunup gösterilecek.
- **Automation artık edit'leri beklemiyor.** Eskiden Apply'a basmayı unutmak automation'ı durduruyordu. Edit'ler profiliyle saklandığı için beklemeye gerek kalmadı.
- **App Intents yok.** SwiftPM build'i App Intents metadata'sını üretmiyor. URL scheme, Shortcuts içinden aynı işi görüyor.
- **Version numarası değişmedi.** Release kararı sana ait.
