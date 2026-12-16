# IPA Store

<p align="center">
  <img src="docs/app-icon.jpg" width="160" alt="IPA Store Icon" />
</p>

**IPA Store**, iPhone (iOS 16.0+ / iPhone SE 2 dahil tüm modern arm64 iPhone'lar) için geliştirilmiş, kendi Apple Kimliğinizle App Store'dan resmi `.ipa` paketlerini aramanızı ve indirmenizi sağlayan yerel bir SwiftUI uygulamasıdır.

## Özellikler
- **App Store Arama:** Uygulama adı veya Bundle ID ile bölge seçerek (TR, US, GB, DE, JP, FR) arama.
- **Apple Kimliği & 2FA Desteği:** Apple Store sunucularına doğrudan bağlantı ve Keychain üzerinde güvenli oturum saklama.
- **Resmi IPA İndirme:** İndirilen `.ipa` arşivine `iTunesMetadata.plist` ve `SC_Info/*.sinf` dosyalarını otomatik ekler.
- **Dosyalar Uygulaması Entegrasyonu:** İndirilen `.ipa` dosyaları iOS Dosyalar uygulamasında görüntülenebilir ve paylaşılabilir.

> **Not:** Bu uygulama yalnızca kendi Apple Kimliğinizle erişebildiğiniz (ücretsiz veya daha önce satın aldığınız) uygulamaların resmi, FairPlay şifreli `.ipa` dosyalarını Apple sunucularından indirir. DRM korumasını atlatmaz.

## Kurulum
GitHub Actions üzerinden otomatik derlenen `IPAStore.ipa` dosyasını **Releases** veya **Actions Artifacts** bölümünden indirip **AltStore**, **SideStore** veya **Sideloadly** ile iPhone'unuza yükleyebilirsiniz.
