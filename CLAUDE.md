# Proje: ZFD_FATURA_KONTROL

SAP'deki elektrik tüketim faturalarını endeks ve tarifeden yeniden hesaplayıp SAP tutarlarıyla karşılaştıran, hatalı ve şüpheli faturaları ALV'de listeleyen klasik ABAP raporu. Depo abapGit biçiminde; SAP'ye abapGit "Pull" ile alınıyor.

Kullanıcıyla Türkçe konuş. Koddaki metinler, yorumlar ve commit mesajları da Türkçe.

## Yapı
- `src/zfd_fatura_kontrol.prog.abap` — tüm kod tek programda, yerel sınıflarla:
  - `lif_okuyucu` + `lcl_dosya_okuyucu` (PC .xlsx/.csv), `lcl_sunucu_okuyucu` (AL11 CSV), `lcl_isu_okuyucu` (iskelet, bağlanmadı)
  - `lcl_ayristir` — başlık eşleme (takma adlar `class_constructor` içinde), sayı/tarih çevirme
  - `lcl_kontrol` — hesap ve kontroller, bulgu üretimi
  - `lcl_rapor` — SALV özet listesi, bulgu listesi, detay penceresi
- `src/zfd_fatura_kontrol.prog.xml` — program özellikleri ve seçim metinleri (yeni parametre eklenirse buraya da `<item>` eklenmeli; metin 8 boşlukla başlar, LENGTH = boşluklar dahil uzunluk)
- `src/zfd_tarife.tabl.xml` — tarife tablosu ZFD_TARIFE (TARIFE + GECERLI_BAS anahtar; fiyatlar tarihli)
- `src/zfd_tarife_bakim.prog.abap` — ZFD_TARIFE bakım programı (SM30 yerine): REUSE_ALV_GRID_DISPLAY_LVC ile düzenlenebilir liste, `lcl_bakim` sınıfı; tarife kodunu `lcl_ayristir=>normalize` ile aynı kuralla saklar (iki yerde aynı tutulmalı)
- `test/ornek_faturalar.csv` — 49 fatura, bilerek 7 hata + 2 uyarı konmuş
- `docs/KURULUM.md` — tablo alanları, örnek tarifeler, dosya biçimi, kontrol listesi

## Hesap kuralları
- tüketim = (son endeks − ilk endeks) × çarpan
- enerji = tüketim × enerji_bf; kademe_lim > 0 ise limitin üstü enerji_bf2 ile
- dağıtım = tüketim × dagitim_bf
- BTV = enerji × btv_oran / 100 (matrah yalnızca enerji bedeli)
- KDV = (enerji + dağıtım + BTV) × kdv_oran / 100
- Dönem içinde fiyat değiştiyse tüketim gün sayısına göre bölünür, her parça kendi fiyatıyla hesaplanır

## Kurallar
- Hedef: ABAP 7.40 SP08 (abaplint.json → syntax.version). 7.50+ sözdizimi kullanma (`+=`, `RAISE EXCEPTION NEW`, vb.).
- Her değişiklikten sonra `npm run lint` çalıştır; 0 bulgu olmadan işi bitmiş sayma. Bu proje SAP'ye bağlı değil, tek otomatik kontrol abaplint.
- abaplint SAP'de etkinleştirmenin yerini tutmaz: değişikliğin SAP'de Pull + etkinleştirme ile denenmesi gerektiğini kullanıcıya söyle.
- Yeni Z nesneleri `src/` altına abapGit adlandırmasıyla (küçük harf, `<ad>.<tip>.abap|xml`).
- Satır en fazla 160 karakter, anahtar kelimeler büyük harf, 2 boşluk girinti.
- Birim fiyatları koda yazma; ZFD_TARIFE'den okunur.

## Açık işler
- ABAP Unit testleri (lcl_kontrol için)
- lcl_isu_okuyucu: ERCH / EVER / EANLH / EABL / ERDK-ERDZ bağlantısı — ERDZ işlem tiplerinin kalemlere eşlemesi kullanıcıdan öğrenilecek
- ZFD_TARIFE_BAKIM taşıma talebine yazmıyor ve değişiklik kaydı tutmuyor; gerekirse eklenecek
