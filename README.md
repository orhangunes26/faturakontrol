# ZFD_FATURA_KONTROL

SAP'deki elektrik tüketim faturalarını endeks ve tarifeden yeniden hesaplayıp SAP tutarlarıyla karşılaştıran, hatalı ve şüpheli faturaları ALV'de listeleyen ABAP raporu.

## Depo yapısı

```
.abapgit.xml                     abapGit ayarları (dil: TR, klasör mantığı: PREFIX, başlangıç: /src/)
src/
  package.devc.xml               paket
  zfd_fatura_kontrol.prog.abap   rapor kaynak kodu
  zfd_fatura_kontrol.prog.xml    rapor özellikleri ve seçim metinleri
  zfd_tarife.tabl.xml            tarife tablosu ZFD_TARIFE
  zfd_tarife_bakim.prog.abap     tarife bakım programı (SM30 yerine)
  zfd_tarife_bakim.prog.xml      bakım programı özellikleri ve seçim metinleri
test/ornek_faturalar.csv         içine bilerek hata konmuş 49 test faturası
docs/KURULUM.md                  tablo, tarife, dosya biçimi ve test ayrıntıları
abaplint.json                    statik kontrol ayarları (ABAP 7.40 SP08)
.vscode/                         editör ayarları ve önerilen eklentiler
.github/workflows/abaplint.yml   her push'ta abaplint
```

abapGit yalnızca `/src/` altını SAP'ye çeker; diğer dosyalar sadece git tarafında durur.

## SAP'ye alma (abapGit)

1. SE80 veya SE21 ile paket oluşturun: `ZFD_FATURA` (veya kendi adınız; paket adı depoda sabit değildir).
2. `ZABAPGIT` (veya `ZABAPGIT_STANDALONE`) → **New Online** → depo URL'si → paket `ZFD_FATURA` → **Pull**.
   Sistem dışarıya çıkamıyorsa: depoyu zip olarak indirin → **New Offline** → **Import zip**.
3. `ZFD_TARIFE_BAKIM` programıyla (SE38) fiyatları girin (`docs/KURULUM.md`, bölüm 1). Tablo bakım ekranı (SM30) üretmeye gerek yok.
4. İsteğe bağlı: SE93 ile bakım programına işlem kodu verin (ör. `ZFD_TARIFE`).
5. `ZFD_FATURA_KONTROL` raporunu `test/ornek_faturalar.csv` ile çalıştırın: 49 faturadan 7 hatalı, 2 uyarılı beklenir.

## Geliştirme akışı (VS Code)

```
git clone <depo-url> && cd zfd-fatura-kontrol
npm install
npm run lint          # SAP'ye bağlanmadan sözdizimi ve kural kontrolü
```

1. Kodu VS Code'da `src/` altında değiştirin. abaplint eklentisi hataları yazarken gösterir.
2. Commit + push. GitHub Actions abaplint'i tekrar çalıştırır.
3. SAP'de abapGit → **Pull** → etkinleştir → test et.

Değişikliği doğrudan SAP'de yaptıysanız (SE38/ADT), abapGit'te **Stage** → commit → push ile depoya geri yazın.

### Canlı sistemde düzenleme

- **ABAP remote filesystem** (`murbani.vscode-abap-remote-fs`): VS Code'dan ADT üzerinden sisteme bağlanır; klasik raporları, etkinleştirmeyi, transportları ve abapGit'i destekler. Sistemde ADT servisleri (SICF `/sap/bc/adt`) açık olmalı.
- SAP'nin resmi **ABAP Development Tools for VS Code** eklentisi şu an yalnızca ABAP Cloud nesnelerini (sınıf, arayüz, CDS, RAP) kapsıyor; bu depodaki gibi seçim ekranlı klasik raporlar için kullanılamaz.

## Kurallar

- ABAP 7.40 SP08 sözdizimi (`abaplint.json` → `syntax.version`). Hedef sistem yükseltilince bu değeri güncelleyin.
- Satır uzunluğu en fazla 160, anahtar kelimeler büyük harf.
- Yeni Z nesneleri `src/` altına abapGit adlandırmasıyla eklenir (`<ad>.<tip>.abap|xml`, küçük harf).
- `main` dalı her zaman SAP'ye çekilebilir durumda tutulur; geliştirmeler ayrı dalda yapılıp abaplint geçtikten sonra birleştirilir.
