# Sesli İlaç Asistanı (İlaç Takip)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Günlük ilaç, haftaya göre değişen doz, saatli bildirim ve **Türkçe sesli okuma (TTS)** destekli açık kaynaklı Android uygulaması (Flutter + Kotlin).

## Özellikler
- **Bugün Ekranı:** O günün hafta gününe göre içilmesi gereken tüm dozlar (saat + miktar), *"İçtim"* / *"Geri al"* ile günlük ilerleme takibi.
- **Türkçe Sesli Bildirim (Arka Planda ve Kilitli Ekranda):**
  - İlaç saati geldiğinde uygulama kapalı olsa bile telefon Türkçe konuşarak uyarır (Android yerel `TextToSpeech` + `AlarmManager` + `BOOT_COMPLETED` desteği).
  - **Okunacak metne siz karar verin:** Genel sesli okuma şablonunu veya her ilaca özel okuma cümlesini `{ilac}`, `{doz}`, `{birim}`, `{saat}`, `{not}` etiketleriyle dilediğiniz gibi düzenleyebilir, **Sesi Test Et** ile anında dinleyebilirsiniz.
- **Esnek Dozaj Programı:**
  - *Hafta içi / Hafta sonu* modu (örn. Pzt–Cum 125 mg, Cmt–Paz 150 mg)
  - *Her gün aynı* modu
  - *Güne özel* modu (her gün için ayrı saat ve doz)
  - Aynı gün içinde birden fazla saat ve farklı doz (örn. 08:00 → 125 mg, 20:00 → 25 mg)
- **İlk Kurulum İzin Rehberi:** Uygulamayı ilk kez kuranlar için Bildirim, Kesin Alarm ve Arka Plan/Pil optimizasyonu izinlerini adım adım ister.
- **Geçmiş:** Son 7 günün içim kayıtları.
- **Tamamen Çevrimdışı:** Veriler yalnızca cihazınızda (`SharedPreferences`) saklanır; internet veya hesap gerekmez.

## İndirme ve Kurulum (Android APK)

Hazır kurulum dosyalarını [**Releases**](https://github.com/iblah60/sesli-ilac-asistani/releases) sayfasından indirebilirsiniz.

### Hangi APK'yı İndirmeliyim?

| Dosya | Kimler İçin? | Açıklama |
|---|---|---|
| **`IlacTakip-arm64.apk`** | **Çoğu modern Android telefon (Önerilen)** | 64-bit ARM işlemcili güncel telefonlar (son 7–8 yılda çıkan Samsung, Xiaomi, Redmi, Poco, Oppo, Vivo, Pixel vb.) için en küçük ve en hızlı paket (~18 MB). |
| **`IlacTakip-armeabi-v7a.apk`** | **Eski 32-bit Android telefonlar** | Daha eski veya giriş seviyesi 32-bit ARM işlemcili cihazlar için (~16 MB). |
| **`IlacTakip-universal.apk`** | **Hangi cihaz olduğunu bilmiyorsanız** | Tüm işlemci mimarilerini (`arm64`, `armeabi-v7a`, `x86_64`) tek dosyada içerir; her Android telefonda ve emülatörde çalışır (~51 MB). |

> **Kurulum Notu:**
> - APK dosyaları doğrudan telefona kurulabilir; kurulum sırasında Android *"Bilinmeyen uygulamalara izin ver"* uyarısı gösterirse izin verin.
> - Xiaomi, Huawei, Oppo gibi cihazlarda arka planda sesli bildirimin kesilmemesi için ilk kurulumda sorulan **Pil Optimizasyonu** iznini vermeniz önerilir.

## Kaynaktan Derleme

```bash
flutter pub get
flutter test
flutter build apk --release --split-per-abi
flutter build apk --release
```

## Lisans

Bu proje **MIT Lisansı** ile açık kaynak olarak lisanslanmıştır. Ayrıntılar için [LICENSE](LICENSE) dosyasına bakabilirsiniz.
