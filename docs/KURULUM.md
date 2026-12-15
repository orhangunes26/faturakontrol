# ZFD_FATURA_KONTROL — Kurulum

Elektrik tüketim faturalarını endeks ve tarifeden yeniden hesaplayıp SAP tutarlarıyla karşılaştıran ABAP raporu.

Gereksinim: ABAP 7.40 SP08 veya üstü (ECC EhP7+ ya da S/4HANA), Unicode sistem.

## 1. Tarife tablosu ZFD_TARIFE (SE11)

Teslim sınıfı **C**, tablo bakımı izinli (Display/Maintenance Allowed).

| Alan | Anahtar | Tip | Uzunluk | Ondalık | Açıklama |
|---|---|---|---|---|---|
| MANDT | X | CLNT (MANDT) | 3 | | Mandant |
| TARIFE | X | CHAR | 20 | | Tarife kodu (faturadaki kodla aynı) |
| GECERLI_BAS | X | DATS | 8 | | Fiyatın geçerli olduğu ilk gün |
| ENERJI_BF | | DEC | 15 | 6 | Enerji birim fiyatı TL/kWh |
| KADEME_LIM | | DEC | 15 | 3 | Kademe limiti kWh/dönem (0 = kademe yok) |
| ENERJI_BF2 | | DEC | 15 | 6 | Kademe üstü enerji birim fiyatı TL/kWh |
| DAGITIM_BF | | DEC | 15 | 6 | Dağıtım birim fiyatı TL/kWh |
| BTV_ORAN | | DEC | 5 | 2 | BTV % |
| KDV_ORAN | | DEC | 5 | 2 | KDV % |
| ACIKLAMA | | CHAR | 60 | | Not (ör. EPDK karar tarihi) |

Teknik ayarlar: veri sınıfı APPL2, boyut kategorisi 0, arabellek yok.

**Tablo bakımı:** Fiyatlar `ZFD_TARIFE_BAKIM` programıyla girilir (SE38 veya SE93 ile verilen işlem kodu). SM30 ekranı üretmeye gerek yoktur.

- Seçim ekranında tarife koduna göre süzülebilir; "Değiştirme modu" işaretli değilse yalnızca görüntülenir.
- Düzenlenebilir listede araç çubuğundan satır eklenir, kopyalanır, silinir; kaydetme düğmesi (Ctrl+S) kontrol yapar, özeti gösterip onay ister.
- Kaydetmeden önce kontroller: tarife ve tarih boş olamaz; enerji fiyatı > 0; fiyatlar ve kademe limiti negatif olamaz; kademe limiti girildiyse kademe üstü fiyat zorunlu; BTV ve KDV 0–100 arası; aynı tarife + tarih iki kez girilemez; seçim dışında kalan bir kaydın üzerine yazılamaz.
- Tarife kodu raporla aynı kuralla saklanır: Türkçe harfler sadeleşir, büyük harfe çevrilir, harf ve rakam dışındaki karakterler atılır (`Ticarethane-1` → `TICARETHANE1`).
- Değiştirme modunda tablo kilitlenir (E_TABLE); başkası açıkken görüntüleme modunda açılır. Kaydedilmemiş değişiklikle çıkılırsa sorulur.
- Yetki: S_TABU_DIS (yetki grubu `&NC&`) veya S_TABU_NAM (tablo ZFD_TARIFE); görüntüleme için ACTVT 03, değiştirme için 02.
- SM30'dan farkı: değişiklikler taşıma talebine yazılmaz ve tablo değişiklik kaydı (SCU3) tutulmaz. Fiyatlar her sistemde (geliştirme, test, canlı) ayrı girilir.

**Fiyat değişikliği:** Eski satırı silmeyin, yeni bir GECERLI_BAS ile yeni satır ekleyin. Dönem ortasında fiyat değişirse program tüketimi gün sayısına göre böler ve her parçayı kendi fiyatıyla hesaplar.

Test için örnek satırlar (ornek_faturalar.csv ile uyumlu, gerçek fiyat değildir):

| TARIFE | GECERLI_BAS | ENERJI_BF | KADEME_LIM | ENERJI_BF2 | DAGITIM_BF | BTV_ORAN | KDV_ORAN |
|---|---|---|---|---|---|---|---|
| MESKEN | 01.01.2026 | 2,100000 | 0 | 0 | 1,450000 | 5,00 | 20,00 |
| TICARETHANE | 01.01.2026 | 3,050000 | 0 | 0 | 1,620000 | 5,00 | 20,00 |
| SANAYI | 01.01.2026 | 2,750000 | 0 | 0 | 0,980000 | 1,00 | 20,00 |
| TARIMSAL | 01.01.2026 | 2,400000 | 0 | 0 | 1,200000 | 5,00 | 20,00 |

## 2. Program (SE38)

1. `ZFD_FATURA_KONTROL` adıyla yürütülebilir program açın, `ZFD_FATURA_KONTROL.abap` içeriğini yapıştırın.
2. Etkinleştirmeden önce ZFD_TARIFE tablosunun etkin olduğundan emin olun.
3. **Seçim metinleri** (Goto → Text Elements → Selection Texts):

| Ad | Metin |
|---|---|
| P_RDOS | Bilgisayardaki dosya |
| P_RSUN | Uygulama sunucusu dosyası |
| P_RISU | IS-U faturalama belgeleri |
| P_FILE | Dosya (.xlsx / .csv) |
| P_SFILE | Sunucu dosya yolu |
| S_TES | Tesisat |
| S_TAR | Dönem bitiş tarihi |
| P_TOLTL | Tutar toleransı (TL) |
| P_TOLK | Tüketim toleransı (kWh) |
| P_ANOM | Anormal tüketim çarpanı |
| P_LOZT | Fatura özet listesi |
| P_LBLG | Bulgu listesi |
| P_HATA | Sadece hatalı ve uyarılı |

4. İsteğe bağlı: SE93 ile `ZFD_FK` işlem kodu (program + seçim ekranı 1000) ve S_TCODE yetkisi.
5. Tarife bakımı için aynı şekilde `ZFD_TARIFE_BAKIM` programı (seçim metinleri: S_TAR = Tarife kodu, P_DEGIS = Değiştirme modu); abapGit ile birlikte gelir.

## 3. Dosya biçimi

İlk satır başlık. Başlık adları esnek okunur (Türkçe karakter, büyük/küçük harf, boşluk ve alt çizgi fark etmez). Programdaki `lcl_ayristir=>class_constructor` içine kendi SAP alan adlarınızı ekleyebilirsiniz.

| Sütun | Zorunlu | Not |
|---|---|---|
| fatura_no | ✓ | |
| tesisat_no | ✓ | |
| tarife | ✓ | ZFD_TARIFE-TARIFE ile eşleşir |
| donem_bas, donem_bit | ✓ | GG.AA.YYYY, YYYY-AA-GG, YYYYAAGG veya Excel tarihi |
| ilk_endeks, son_endeks | ✓ | |
| carpan | | Boşsa 1 |
| tuketim, enerji, dagitim, btv, kdv, toplam | | SAP'deki değerler; boş olan kalem karşılaştırılmaz |

- **.xlsx** tercih edilir (ilk sayfa okunur).
- **.csv** UTF-8 olmalı (Excel'de "CSV UTF-8" olarak kaydedin); ayırıcı `;` veya `,` otomatik bulunur. Tırnak içinde ayırıcı geçen hücreler desteklenmez.
- Sayılar `1.234,56` veya `1234.56` olabilir. Binlik ayırıcılı tam sayı (`1.234`) ondalık olarak okunur, bu yüzden binlik ayırıcı kullanmayın.

## 4. Çalıştırma

- **Ön planda:** Dosyayı seçin, F8. Fatura numarasına tıklayınca veya satıra çift tıklayınca kalem kalem karşılaştırma ve bulgular açılır.
- **Arka planda (SM36):** "Uygulama sunucusu dosyası" seçeneğiyle bir varyant kaydedin. Dosyayı AL11'deki bir dizine koyun. Liste, işin spool çıktısına yazılır.
- ALV'de düzen kaydedilebilir, filtre ve sıralama yapılabilir, Excel'e aktarılabilir.

## 5. Kontroller

| Kontrol | Seviye |
|---|---|
| Tüketim = (son − ilk endeks) × çarpan | Hata |
| Enerji ve dağıtım bedeli (kademe ve dönem içi fiyat değişikliği dahil) | Hata |
| BTV = enerji bedeli × oran; KDV = (enerji + dağıtım + BTV) × oran | Hata |
| SAP kalemlerinin toplamı = fatura toplamı | Hata |
| Son endeks < ilk endeks | Hata |
| Tarife kodu tabloda yok veya dönem başında geçerli fiyat yok | Hata |
| Aynı fatura numarası birden fazla; aynı tesisat + aynı dönem | Hata |
| Aynı tesisatta dönem çakışması | Hata |
| İlk endeks ≠ önceki faturanın son endeksi | Uyarı |
| Günlük tüketim, diğer dönemlerin ortancasının çarpan katı üstünde/altında; sıfır tüketim | Uyarı |

## 6. Test

`ornek_faturalar.csv` dosyasını yukarıdaki örnek tarifelerle çalıştırın. 49 faturadan 7'si hatalı, 2'si uyarılı çıkmalı:
KDV %10 uygulanmış, eski dağıtım fiyatı, sanayiye %5 BTV, çarpansız tüketim, toplam yanlış toplanmış, aynı dönem iki kez faturalanmış, tanımsız tarife (hata); endeks sürekliliği bozuk, anormal tüketim (uyarı).

## 7. IS-U bağlantısı (sonraki adım)

`lcl_isu_okuyucu` iskelet olarak bırakıldı. ERCH / EVER / EANLH / EABL / ERDK-ERDZ tablolarından okuma, basım belgesi kalemlerinin şirketinizdeki işlem tiplerine eşlenmesini gerektirir. Bu eşleme netleşince yalnızca bu sınıf doldurulur; kontrol ve rapor katmanı değişmez.
