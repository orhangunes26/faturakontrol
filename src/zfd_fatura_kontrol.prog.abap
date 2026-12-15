*&---------------------------------------------------------------------*
*& Report ZFD_FATURA_KONTROL
*&---------------------------------------------------------------------*
*& Elektrik tüketim faturası doğrulama
*&
*& Her faturayı endeks ve tarifeden yeniden hesaplar, SAP'deki
*& tutarlarla karşılaştırır, hatalı ve şüpheli faturaları ALV'de listeler.
*&
*& Katmanlar
*&   lif_okuyucu   : veri kaynağı (PC dosyası / uygulama sunucusu / IS-U)
*&   lcl_ayristir  : başlık eşleme, sayı ve tarih çevirme
*&   lcl_kontrol   : hesap ve kontrol kuralları, bulgu üretimi
*&   lcl_rapor     : ALV özet listesi, bulgu listesi, detay penceresi
*&
*& Gereksinim : ABAP 7.40 SP08 veya üstü (ECC EhP7+ / S/4HANA)
*&              Z tablo ZFD_TARIFE (KURULUM.md)
*&---------------------------------------------------------------------*
REPORT zfd_fatura_kontrol.

INCLUDE <icon>.

TABLES sscrfields.

*----------------------------------------------------------------------*
* Tipler
*----------------------------------------------------------------------*
TYPES: ty_kwh TYPE p LENGTH 15 DECIMALS 3,
       ty_tl  TYPE p LENGTH 15 DECIMALS 2,
       ty_hp  TYPE p LENGTH 16 DECIMALS 6.     " ara hesap hassasiyeti

TYPES tt_hp TYPE STANDARD TABLE OF ty_hp WITH EMPTY KEY.

" Dosyadan okunan ham hücreler
TYPES: tt_hucre TYPE STANDARD TABLE OF string WITH EMPTY KEY,
       tt_satir TYPE STANDARD TABLE OF tt_hucre WITH EMPTY KEY.

" Bir fatura (SAP'deki değerler)
TYPES: BEGIN OF ty_fatura,
         sira       TYPE i,          " dosyadaki satır no
         fatura_no  TYPE char20,
         tesisat_no TYPE char20,
         tarife     TYPE char20,
         donem_bas  TYPE d,
         donem_bit  TYPE d,
         ilk_endeks TYPE ty_kwh,
         son_endeks TYPE ty_kwh,
         carpan     TYPE ty_kwh,
         tuketim    TYPE ty_kwh,
         enerji     TYPE ty_tl,
         dagitim    TYPE ty_tl,
         btv        TYPE ty_tl,
         kdv        TYPE ty_tl,
         toplam     TYPE ty_tl,
         eksik      TYPE string,     " ;ALAN1;ALAN2; biçiminde boş alanlar
       END OF ty_fatura,
       tt_fatura TYPE STANDARD TABLE OF ty_fatura WITH EMPTY KEY.

" Kontrol sonucu (ALV satırı)
TYPES: BEGIN OF ty_sonuc,
         isik    TYPE icon_d,
         durum   TYPE char10,
         oncelik TYPE i.                " 1 hata, 2 uyarı, 3 doğru
         INCLUDE TYPE ty_fatura.
TYPES:   b_tuketim TYPE ty_kwh,
         b_enerji  TYPE ty_tl,
         b_dagitim TYPE ty_tl,
         b_btv     TYPE ty_tl,
         b_kdv     TYPE ty_tl,
         b_toplam  TYPE ty_tl,
         fark      TYPE ty_tl,
         bulgu_say TYPE i,
         bulgular  TYPE char255,
         b_var     TYPE abap_bool,      " beklenen tutar hesaplanabildi
         t_color   TYPE lvc_t_scol,
       END OF ty_sonuc,
       tt_sonuc TYPE STANDARD TABLE OF ty_sonuc WITH EMPTY KEY.

" Tek bir bulgu
TYPES: BEGIN OF ty_bulgu,
         isik       TYPE icon_d,
         durum      TYPE char10,
         sira       TYPE i,
         seviye     TYPE char1,         " E hata, W uyarı
         fatura_no  TYPE char20,
         tesisat_no TYPE char20,
         kontrol    TYPE char40,
         aciklama   TYPE char255,
       END OF ty_bulgu,
       tt_bulgu TYPE STANDARD TABLE OF ty_bulgu WITH EMPTY KEY.

TYPES tt_tarife TYPE STANDARD TABLE OF zfd_tarife WITH EMPTY KEY.

DATA: gv_tes   TYPE char20,
      gv_tarih TYPE d.

*----------------------------------------------------------------------*
* Seçim ekranı
*----------------------------------------------------------------------*
SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE gv_t1.
  PARAMETERS: p_rdos RADIOBUTTON GROUP src DEFAULT 'X' USER-COMMAND src,
              p_rsun RADIOBUTTON GROUP src,
              p_risu RADIOBUTTON GROUP src.
  SELECTION-SCREEN SKIP.
  PARAMETERS: p_file  TYPE localfile LOWER CASE MODIF ID dos,
              p_sfile TYPE char255   LOWER CASE MODIF ID sun.
  SELECT-OPTIONS: s_tes FOR gv_tes   MODIF ID isu ##NEEDED,
                  s_tar FOR gv_tarih MODIF ID isu ##NEEDED.
SELECTION-SCREEN END OF BLOCK b1.

SELECTION-SCREEN BEGIN OF BLOCK b2 WITH FRAME TITLE gv_t2.
  PARAMETERS: p_toltl TYPE ty_tl  DEFAULT '0.05',
              p_tolk  TYPE ty_kwh DEFAULT '0.5',
              p_anom  TYPE ty_tl  DEFAULT '2.5'.
SELECTION-SCREEN END OF BLOCK b2.

SELECTION-SCREEN BEGIN OF BLOCK b3 WITH FRAME TITLE gv_t3.
  PARAMETERS: p_lozt RADIOBUTTON GROUP lst DEFAULT 'X' ##NEEDED,
              p_lblg RADIOBUTTON GROUP lst,
              p_hata AS CHECKBOX DEFAULT 'X'.
SELECTION-SCREEN END OF BLOCK b3.

*----------------------------------------------------------------------*
* Hata sınıfı
*----------------------------------------------------------------------*
CLASS lcx_hata DEFINITION INHERITING FROM cx_static_check FINAL.
  PUBLIC SECTION.
    DATA mv_text TYPE string READ-ONLY.
    METHODS constructor IMPORTING iv_text TYPE string OPTIONAL.
    METHODS if_message~get_text REDEFINITION.
ENDCLASS.

CLASS lcx_hata IMPLEMENTATION.
  METHOD constructor.
    super->constructor( ).
    mv_text = iv_text.
  ENDMETHOD.
  METHOD if_message~get_text.
    result = mv_text.
  ENDMETHOD.
ENDCLASS.

*----------------------------------------------------------------------*
* Veri kaynağı arayüzü
*----------------------------------------------------------------------*
INTERFACE lif_okuyucu.
  METHODS oku RETURNING VALUE(rt_fatura) TYPE tt_fatura
              RAISING   lcx_hata.
ENDINTERFACE.

*----------------------------------------------------------------------*
* Ayrıştırıcı: başlık eşleme, sayı / tarih çevirme
*----------------------------------------------------------------------*
CLASS lcl_ayristir DEFINITION FINAL.
  PUBLIC SECTION.
    CLASS-METHODS:
      class_constructor,
      normalize      IMPORTING iv TYPE csequence RETURNING VALUE(rv) TYPE string,
      sayi           IMPORTING iv TYPE string EXPORTING ev TYPE ty_hp ev_ok TYPE abap_bool,
      tarih          IMPORTING iv TYPE string RETURNING VALUE(rv) TYPE d,
      csv_satirlar   IMPORTING it_metin TYPE string_table RETURNING VALUE(rt) TYPE tt_satir,
      fatura_listesi IMPORTING it_satir TYPE tt_satir RETURNING VALUE(rt) TYPE tt_fatura
                     RAISING lcx_hata.
  PRIVATE SECTION.
    TYPES: BEGIN OF ty_alan,
             alan    TYPE string,    " ty_fatura bileşen adı
             takma   TYPE string,    " normalize edilmiş başlık adları
             zorunlu TYPE abap_bool,
           END OF ty_alan.
    CLASS-DATA gt_alan TYPE STANDARD TABLE OF ty_alan WITH EMPTY KEY.
ENDCLASS.

CLASS lcl_ayristir IMPLEMENTATION.

  METHOD class_constructor.
    " Sütun başlıkları esnek okunur; buraya kendi SAP alan adlarınızı ekleyin
    gt_alan = VALUE #(
      ( alan = `FATURA_NO`  zorunlu = abap_true takma = `FATURANO;FATURANUMARASI;BELGENO;BELNR;OPBEL` )
      ( alan = `TESISAT_NO` zorunlu = abap_true takma = `TESISATNO;TESISAT;ANLAGE;SOZLESMEHESABI;VKONT;ABONENO;ABONE` )
      ( alan = `TARIFE`     zorunlu = abap_true takma = `TARIFE;TARIFEGRUBU;TARIFEKODU;TARIFTYP;ABONEGRUBU` )
      ( alan = `DONEM_BAS`  zorunlu = abap_true takma = `DONEMBAS;DONEMBASLANGIC;DONEMBASLANGICI;ILKTARIH;BEGABRPE;BASLANGIC` )
      ( alan = `DONEM_BIT`  zorunlu = abap_true takma = `DONEMBIT;DONEMBITIS;DONEMSONU;SONTARIH;ENDABRPE;BITIS` )
      ( alan = `ILK_ENDEKS` zorunlu = abap_true takma = `ILKENDEKS;ONCEKIENDEKS;ESKIENDEKS` )
      ( alan = `SON_ENDEKS` zorunlu = abap_true takma = `SONENDEKS;YENIENDEKS` )
      ( alan = `CARPAN`     takma = `CARPAN;SAYACCARPANI;ZWFAKT` )
      ( alan = `TUKETIM`    takma = `TUKETIMKWH;TUKETIM;KWH;ABRMENGE` )
      ( alan = `ENERJI`     takma = `ENERJIBEDELI;ENERJI;AKTIFENERJIBEDELI` )
      ( alan = `DAGITIM`    takma = `DAGITIMBEDELI;DAGITIM` )
      ( alan = `BTV`        takma = `BTV;BELEDIYETUKETIMVERGISI` )
      ( alan = `KDV`        takma = `KDV` )
      ( alan = `TOPLAM`     takma = `TOPLAM;FATURATUTARI;TOPLAMTUTAR;GENELTOPLAM;FATURATOPLAMI` ) ).
  ENDMETHOD.

  METHOD normalize.
    rv = iv.
    TRANSLATE rv USING 'ÇCĞGİIÖOŞSÜUçcğgıiöoşsüu'.
    rv = to_upper( rv ).
    REPLACE ALL OCCURRENCES OF REGEX '[^A-Z0-9]' IN rv WITH ``.
  ENDMETHOD.

  METHOD sayi.
    DATA lv TYPE string.
    CLEAR: ev, ev_ok.
    lv = iv.
    REPLACE ALL OCCURRENCES OF REGEX '\s|TL|₺' IN lv WITH ``.
    IF lv IS INITIAL.
      RETURN.
    ENDIF.
    " 1.234,56 (TR)  ->  1234.56     |  1,234.56 (EN)  ->  1234.56
    DATA(lv_vir) = find( val = lv sub = `,` occ = -1 ).
    DATA(lv_nok) = find( val = lv sub = `.` occ = -1 ).
    IF lv_vir >= 0 AND lv_nok >= 0.
      IF lv_vir > lv_nok.
        REPLACE ALL OCCURRENCES OF `.` IN lv WITH ``.
        REPLACE `,` IN lv WITH `.`.
      ELSE.
        REPLACE ALL OCCURRENCES OF `,` IN lv WITH ``.
      ENDIF.
    ELSEIF lv_vir >= 0.
      REPLACE ALL OCCURRENCES OF `,` IN lv WITH `.`.
    ENDIF.
    TRY.
        ev    = lv.
        ev_ok = abap_true.
      CATCH cx_sy_conversion_no_number cx_sy_conversion_overflow.
        CLEAR ev.
    ENDTRY.
  ENDMETHOD.

  METHOD tarih.
    DATA: lv TYPE string, g1 TYPE string, g2 TYPE string, g3 TYPE string,
          lv_seri TYPE i.
    CLEAR rv.
    lv = condense( iv ).
    IF lv IS INITIAL.
      RETURN.
    ENDIF.

    FIND REGEX '^(\d{1,2})[./-](\d{1,2})[./-](\d{4})' IN lv SUBMATCHES g1 g2 g3.
    IF sy-subrc = 0.                                   " GG.AA.YYYY
      rv = |{ g3 }{ g2 ALIGN = RIGHT WIDTH = 2 PAD = '0' }{ g1 ALIGN = RIGHT WIDTH = 2 PAD = '0' }|.
    ELSE.
      FIND REGEX '^(\d{4})-(\d{1,2})-(\d{1,2})' IN lv SUBMATCHES g1 g2 g3.
      IF sy-subrc = 0.                                 " YYYY-AA-GG
        rv = |{ g1 }{ g2 ALIGN = RIGHT WIDTH = 2 PAD = '0' }{ g3 ALIGN = RIGHT WIDTH = 2 PAD = '0' }|.
      ELSE.
        FIND REGEX '^\d{8}$' IN lv.
        IF sy-subrc = 0.                               " YYYYAAGG
          rv = lv.
        ELSE.
          FIND REGEX '^(\d{1,5})([.,]0+)?$' IN lv SUBMATCHES g1.
          IF sy-subrc = 0.                             " Excel seri numarası
            lv_seri = g1.
            rv = '18991230'.
            rv = rv + lv_seri.
          ENDIF.
        ENDIF.
      ENDIF.
    ENDIF.

    IF rv IS NOT INITIAL.
      CALL FUNCTION 'DATE_CHECK_PLAUSIBILITY'
        EXPORTING
          date                      = rv
        EXCEPTIONS
          plausibility_check_failed = 1
          OTHERS                    = 2.
      IF sy-subrc <> 0.
        CLEAR rv.
      ENDIF.
    ENDIF.
  ENDMETHOD.

  METHOD csv_satirlar.
    DATA: lv_sep   TYPE string,
          lt_hucre TYPE tt_hucre.

    LOOP AT it_metin INTO DATA(lv_satir).
      REPLACE ALL OCCURRENCES OF |\r| IN lv_satir WITH ``.
      IF condense( lv_satir ) = ``.
        CONTINUE.
      ENDIF.
      IF lv_sep IS INITIAL.        " ayırıcıyı başlık satırından bul
        lv_sep = COND #( WHEN count( val = lv_satir sub = `;` ) >= count( val = lv_satir sub = `,` )
                         THEN `;` ELSE `,` ).
      ENDIF.
      SPLIT lv_satir AT lv_sep INTO TABLE lt_hucre.
      APPEND lt_hucre TO rt.
    ENDLOOP.
  ENDMETHOD.

  METHOD fatura_listesi.
    TYPES: BEGIN OF ty_esle,
             alan  TYPE string,
             kolon TYPE i,
           END OF ty_esle.
    DATA: lt_esle  TYPE STANDARD TABLE OF ty_esle WITH EMPTY KEY,
          ls_f     TYPE ty_fatura,
          lv_deger TYPE string,
          lv_tip   TYPE c LENGTH 1,
          lv_hp    TYPE ty_hp,
          lv_ok    TYPE abap_bool,
          lv_eksik TYPE string.
    FIELD-SYMBOLS <fs> TYPE any.

    IF lines( it_satir ) < 2.
      RAISE EXCEPTION TYPE lcx_hata
        EXPORTING iv_text = `Dosyada başlık satırı ve en az bir fatura satırı olmalı.`.
    ENDIF.

    " 1) Başlıkları alanlara eşle
    DATA(lt_baslik) = it_satir[ 1 ].
    LOOP AT gt_alan INTO DATA(ls_alan).
      LOOP AT lt_baslik INTO DATA(lv_baslik).
        DATA(lv_kolon) = sy-tabix.
        DATA(lv_n) = normalize( lv_baslik ).
        IF lv_n IS NOT INITIAL AND
           ( lv_n = normalize( ls_alan-alan ) OR |;{ ls_alan-takma };| CS |;{ lv_n };| ).
          APPEND VALUE #( alan = ls_alan-alan kolon = lv_kolon ) TO lt_esle.
          EXIT.
        ENDIF.
      ENDLOOP.
      IF ls_alan-zorunlu = abap_true AND NOT line_exists( lt_esle[ alan = ls_alan-alan ] ).
        lv_eksik = |{ lv_eksik } { ls_alan-alan }|.
      ENDIF.
    ENDLOOP.
    IF lv_eksik IS NOT INITIAL.
      RAISE EXCEPTION TYPE lcx_hata
        EXPORTING iv_text = |Dosyada zorunlu sütun bulunamadı:{ lv_eksik }|.
    ENDIF.

    " 2) Satırları faturaya çevir
    LOOP AT it_satir INTO DATA(lt_hucre) FROM 2.
      DATA(lv_sira) = sy-tabix - 1.
      IF REDUCE string( INIT s = `` FOR c IN lt_hucre NEXT s = s && condense( c ) ) = ``.
        CONTINUE.                                      " boş satır
      ENDIF.

      CLEAR ls_f.
      ls_f-sira   = lv_sira.
      ls_f-carpan = 1.
      ls_f-eksik  = `;`.

      LOOP AT gt_alan INTO ls_alan.
        CLEAR lv_deger.
        READ TABLE lt_esle INTO DATA(ls_e) WITH KEY alan = ls_alan-alan.
        IF sy-subrc = 0.
          READ TABLE lt_hucre INTO lv_deger INDEX ls_e-kolon.
        ENDIF.
        REPLACE ALL OCCURRENCES OF `"` IN lv_deger WITH ``.
        lv_deger = condense( lv_deger ).

        ASSIGN COMPONENT ls_alan-alan OF STRUCTURE ls_f TO <fs>.
        DESCRIBE FIELD <fs> TYPE lv_tip.
        CASE lv_tip.
          WHEN 'D'.
            <fs> = tarih( lv_deger ).
            IF <fs> IS INITIAL.
              ls_f-eksik = |{ ls_f-eksik }{ ls_alan-alan };|.
            ENDIF.
          WHEN 'P'.
            IF lv_deger IS INITIAL.
              IF ls_alan-alan <> `CARPAN`.             " boş çarpan = 1
                ls_f-eksik = |{ ls_f-eksik }{ ls_alan-alan };|.
              ENDIF.
            ELSE.
              sayi( EXPORTING iv = lv_deger IMPORTING ev = lv_hp ev_ok = lv_ok ).
              IF lv_ok = abap_true.
                <fs> = lv_hp.
              ELSE.
                ls_f-eksik = |{ ls_f-eksik }{ ls_alan-alan };|.
              ENDIF.
            ENDIF.
          WHEN OTHERS.
            <fs> = lv_deger.
            IF lv_deger IS INITIAL.
              ls_f-eksik = |{ ls_f-eksik }{ ls_alan-alan };|.
            ENDIF.
        ENDCASE.
      ENDLOOP.

      IF ls_f-carpan = 0.
        ls_f-carpan = 1.
      ENDIF.
      APPEND ls_f TO rt.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
* Okuyucu 1: Kullanıcının bilgisayarındaki .xlsx / .csv dosyası
*----------------------------------------------------------------------*
CLASS lcl_dosya_okuyucu DEFINITION FINAL.
  PUBLIC SECTION.
    INTERFACES lif_okuyucu.
    METHODS constructor IMPORTING iv_dosya TYPE string.
  PRIVATE SECTION.
    DATA mv_dosya TYPE string.
    METHODS csv_oku  RETURNING VALUE(rt) TYPE tt_satir RAISING lcx_hata.
    METHODS xlsx_oku RETURNING VALUE(rt) TYPE tt_satir RAISING lcx_hata.
ENDCLASS.

CLASS lcl_dosya_okuyucu IMPLEMENTATION.

  METHOD constructor.
    mv_dosya = iv_dosya.
  ENDMETHOD.

  METHOD lif_okuyucu~oku.
    IF sy-batch = abap_true.
      RAISE EXCEPTION TYPE lcx_hata
        EXPORTING iv_text = `Arka planda bilgisayardan dosya okunamaz; uygulama sunucusu seçeneğini kullanın.`.
    ENDIF.
    DATA(lt_satir) = COND tt_satir( WHEN to_upper( mv_dosya ) CP '*.XLSX' THEN xlsx_oku( ) ELSE csv_oku( ) ).
    rt_fatura = lcl_ayristir=>fatura_listesi( lt_satir ).
  ENDMETHOD.

  METHOD csv_oku.
    DATA lt_metin TYPE string_table.
    cl_gui_frontend_services=>gui_upload(
      EXPORTING  filename = mv_dosya
                 filetype = 'ASC'
                 codepage = '4110'               " UTF-8
      CHANGING   data_tab = lt_metin
      EXCEPTIONS OTHERS   = 1 ).
    IF sy-subrc <> 0.
      RAISE EXCEPTION TYPE lcx_hata EXPORTING iv_text = |Dosya okunamadı: { mv_dosya }|.
    ENDIF.
    rt = lcl_ayristir=>csv_satirlar( lt_metin ).
  ENDMETHOD.

  METHOD xlsx_oku.
    DATA: lt_bin TYPE solix_tab,
          lv_len TYPE i,
          lt_ws  TYPE if_fdt_doc_spreadsheet=>t_worksheet_names,
          lr_tab TYPE REF TO data.
    FIELD-SYMBOLS: <lt_tab> TYPE STANDARD TABLE,
                   <ls_row> TYPE any,
                   <lv_hc>  TYPE any.

    cl_gui_frontend_services=>gui_upload(
      EXPORTING  filename   = mv_dosya
                 filetype   = 'BIN'
      IMPORTING  filelength = lv_len
      CHANGING   data_tab   = lt_bin
      EXCEPTIONS OTHERS     = 1 ).
    IF sy-subrc <> 0.
      RAISE EXCEPTION TYPE lcx_hata EXPORTING iv_text = |Dosya okunamadı: { mv_dosya }|.
    ENDIF.

    TRY.
        DATA(lo_xl) = NEW cl_fdt_xl_spreadsheet(
          document_name = mv_dosya
          xdocument     = cl_bcs_convert=>solix_to_xstring( it_solix = lt_bin iv_size = lv_len ) ).
        lo_xl->if_fdt_doc_spreadsheet~get_worksheet_names( IMPORTING worksheet_names = lt_ws ).
        lr_tab = lo_xl->if_fdt_doc_spreadsheet~get_itab_from_worksheet( lt_ws[ 1 ] ).
      CATCH cx_root INTO DATA(lx).
        RAISE EXCEPTION TYPE lcx_hata EXPORTING iv_text = |Excel okunamadı: { lx->get_text( ) }|.
    ENDTRY.

    ASSIGN lr_tab->* TO <lt_tab>.
    LOOP AT <lt_tab> ASSIGNING <ls_row>.
      DATA(lt_hucre) = VALUE tt_hucre( ).
      DO.
        ASSIGN COMPONENT sy-index OF STRUCTURE <ls_row> TO <lv_hc>.
        IF sy-subrc <> 0.
          EXIT.
        ENDIF.
        APPEND CONV string( <lv_hc> ) TO lt_hucre.
      ENDDO.
      APPEND lt_hucre TO rt.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
* Okuyucu 2: Uygulama sunucusundaki CSV (arka plan işi için)
*----------------------------------------------------------------------*
CLASS lcl_sunucu_okuyucu DEFINITION FINAL.
  PUBLIC SECTION.
    INTERFACES lif_okuyucu.
    METHODS constructor IMPORTING iv_yol TYPE string.
  PRIVATE SECTION.
    DATA mv_yol TYPE string.
ENDCLASS.

CLASS lcl_sunucu_okuyucu IMPLEMENTATION.

  METHOD constructor.
    mv_yol = iv_yol.
  ENDMETHOD.

  METHOD lif_okuyucu~oku.
    DATA: lt_metin TYPE string_table,
          lv_satir TYPE string,
          lv_fn    TYPE authb-filename.

    lv_fn = mv_yol.
    CALL FUNCTION 'AUTHORITY_CHECK_DATASET'
      EXPORTING
        activity         = 'READ'
        filename         = lv_fn
      EXCEPTIONS
        no_authority     = 1
        activity_unknown = 2
        OTHERS           = 3.
    IF sy-subrc <> 0.
      RAISE EXCEPTION TYPE lcx_hata EXPORTING iv_text = |Dosyayı okuma yetkiniz yok: { mv_yol }|.
    ENDIF.

    DATA(lv_acik) = abap_false.
    TRY.
        OPEN DATASET mv_yol FOR INPUT IN TEXT MODE ENCODING UTF-8
             SKIPPING BYTE-ORDER MARK IGNORING CONVERSION ERRORS.
        lv_acik = xsdbool( sy-subrc = 0 ).
      CATCH cx_sy_file_access_error.
        lv_acik = abap_false.
    ENDTRY.
    IF lv_acik = abap_false.
      RAISE EXCEPTION TYPE lcx_hata EXPORTING iv_text = |Sunucu dosyası açılamadı: { mv_yol }|.
    ENDIF.
    DO.
      READ DATASET mv_yol INTO lv_satir.
      IF sy-subrc <> 0.
        EXIT.
      ENDIF.
      APPEND lv_satir TO lt_metin.
    ENDDO.
    CLOSE DATASET mv_yol.

    rt_fatura = lcl_ayristir=>fatura_listesi( lcl_ayristir=>csv_satirlar( lt_metin ) ).
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
* Okuyucu 3: Doğrudan IS-U faturalama belgelerinden (sisteme göre bağlanacak)
*----------------------------------------------------------------------*
CLASS lcl_isu_okuyucu DEFINITION FINAL.
  PUBLIC SECTION.
    INTERFACES lif_okuyucu.
ENDCLASS.

CLASS lcl_isu_okuyucu IMPLEMENTATION.
  METHOD lif_okuyucu~oku.
    " Bağlanacak kaynaklar (sistemde doğrulanmalı):
    "   ERCH   faturalama belgesi başlığı : BELNR, VERTRAG, BEGABRPE, ENDABRPE
    "          (SIMULATION ve STORNODAT dolu olanlar hariç)
    "   EVER   sözleşme -> ANLAGE (tesisat)
    "   EANLH  tesisat tarihçesi -> TARIFTYP (tarife tipi, dönem tarihine göre)
    "   EABL / EABLG  sayaç okumaları -> V_ZWSTAND (endeks), ZWFAKT (çarpan)
    "   ERDK / ERDZ   basım belgesi ve kalemleri -> enerji, dağıtım, BTV, KDV, toplam
    "                 (kalemlerin hangi işlem tipine karşılık geldiği şirkete özgüdür)
    " Filtre: s_tes (tesisat), s_tar (dönem bitiş tarihi)
    " Her belge için ty_fatura doldurulup rt_fatura'ya eklenmeli.
    RAISE EXCEPTION TYPE lcx_hata
      EXPORTING iv_text = `IS-U okuyucu henüz sisteminize göre bağlanmadı (lcl_isu_okuyucu). Şimdilik dosya seçeneğini kullanın.`.
  ENDMETHOD.
ENDCLASS.

*----------------------------------------------------------------------*
* Kontrol motoru
*----------------------------------------------------------------------*
CLASS lcl_kontrol DEFINITION FINAL.
  PUBLIC SECTION.
    DATA mt_bulgu TYPE tt_bulgu READ-ONLY.
    METHODS constructor IMPORTING it_tarife  TYPE tt_tarife
                                  iv_tol_tl  TYPE ty_tl
                                  iv_tol_kwh TYPE ty_kwh
                                  iv_anom    TYPE ty_tl.
    METHODS calistir IMPORTING it_fatura       TYPE tt_fatura
                     RETURNING VALUE(rt_sonuc) TYPE tt_sonuc.
  PRIVATE SECTION.
    DATA: mt_tarife  TYPE tt_tarife,
          mv_tol_tl  TYPE ty_tl,
          mv_tol_kwh TYPE ty_kwh,
          mv_anom    TYPE ty_tl.
    METHODS:
      tekil       CHANGING cs_s TYPE ty_sonuc,
      beklenen    EXPORTING ev_neden TYPE string CHANGING cs_s TYPE ty_sonuc,
      kalem       IMPORTING is_s TYPE ty_sonuc iv_alan TYPE string iv_ad TYPE string iv_kontrol TYPE string
                  RETURNING VALUE(rv_hata) TYPE abap_bool,
      capraz      IMPORTING it_sonuc TYPE tt_sonuc,
      sonuclandir CHANGING ct_sonuc TYPE tt_sonuc,
      bos         IMPORTING is_s TYPE ty_sonuc iv TYPE csequence RETURNING VALUE(rv) TYPE abap_bool,
      bulgu_ekle  IMPORTING is_s TYPE ty_sonuc iv_sev TYPE char1 iv_kontrol TYPE csequence iv_aciklama TYPE csequence,
      renk        IMPORTING iv_alan TYPE csequence iv_col TYPE i CHANGING ct TYPE lvc_t_scol,
      f           IMPORTING iv TYPE numeric RETURNING VALUE(rv) TYPE string.
ENDCLASS.

CLASS lcl_kontrol IMPLEMENTATION.

  METHOD constructor.
    mt_tarife  = it_tarife.
    mv_tol_tl  = iv_tol_tl.
    mv_tol_kwh = iv_tol_kwh.
    mv_anom    = COND #( WHEN iv_anom > 1 THEN iv_anom ELSE '2.5' ).
    " Tarife kodları normalize edilerek eşlenir (MESKEN, mesken, Mesken aynı)
    LOOP AT mt_tarife ASSIGNING FIELD-SYMBOL(<t>).
      <t>-tarife = lcl_ayristir=>normalize( <t>-tarife ).
    ENDLOOP.
  ENDMETHOD.

  METHOD calistir.
    CLEAR mt_bulgu.
    LOOP AT it_fatura INTO DATA(ls_f).
      DATA(ls_s) = CORRESPONDING ty_sonuc( ls_f ).
      tekil( CHANGING cs_s = ls_s ).
      APPEND ls_s TO rt_sonuc.
    ENDLOOP.
    capraz( rt_sonuc ).
    sonuclandir( CHANGING ct_sonuc = rt_sonuc ).
  ENDMETHOD.

  "--- Tek faturaya ait kontroller
  METHOD tekil.
    DATA: lv_eksik TYPE string,
          lv_hp    TYPE ty_hp,
          lv_hata  TYPE abap_bool.

    " Eksik alan
    LOOP AT VALUE string_table( ( `FATURA_NO` ) ( `TESISAT_NO` ) ( `TARIFE` ) ( `DONEM_BAS` )
                                ( `DONEM_BIT` ) ( `ILK_ENDEKS` ) ( `SON_ENDEKS` ) ) INTO DATA(lv_a).
      IF bos( is_s = cs_s iv = lv_a ) = abap_true.
        lv_eksik = |{ lv_eksik } { lv_a }|.
      ENDIF.
    ENDLOOP.
    IF lv_eksik IS NOT INITIAL.
      bulgu_ekle( is_s = cs_s iv_sev = 'E' iv_kontrol = 'Eksik alan'
                  iv_aciklama = |Boş veya okunamayan:{ lv_eksik }| ).
    ENDIF.

    " SAP kalemleri kendi içinde tutarlı mı
    IF bos( is_s = cs_s iv = `ENERJI` ) = abap_false AND bos( is_s = cs_s iv = `DAGITIM` ) = abap_false AND
       bos( is_s = cs_s iv = `BTV` ) = abap_false AND bos( is_s = cs_s iv = `KDV` ) = abap_false AND
       bos( is_s = cs_s iv = `TOPLAM` ) = abap_false.
      lv_hp = cs_s-enerji + cs_s-dagitim + cs_s-btv + cs_s-kdv.
      IF abs( lv_hp - cs_s-toplam ) > mv_tol_tl.
        bulgu_ekle( is_s = cs_s iv_sev = 'E' iv_kontrol = 'Kalem toplamı'
                    iv_aciklama = |SAP kalemleri { f( lv_hp ) } ediyor, fatura toplamı { f( cs_s-toplam ) }| ).
      ENDIF.
    ENDIF.

    " Dönem
    IF bos( is_s = cs_s iv = `DONEM_BAS` ) = abap_true OR bos( is_s = cs_s iv = `DONEM_BIT` ) = abap_true.
      RETURN.
    ENDIF.
    IF cs_s-donem_bit < cs_s-donem_bas.
      bulgu_ekle( is_s = cs_s iv_sev = 'E' iv_kontrol = 'Dönem çakışması'
                  iv_aciklama = |Dönem bitişi ({ cs_s-donem_bit DATE = USER }) başlangıçtan önce| ).
      RETURN.
    ENDIF.

    " Endeks ve tüketim
    IF bos( is_s = cs_s iv = `ILK_ENDEKS` ) = abap_true OR bos( is_s = cs_s iv = `SON_ENDEKS` ) = abap_true.
      RETURN.
    ENDIF.
    IF cs_s-son_endeks < cs_s-ilk_endeks.
      bulgu_ekle( is_s = cs_s iv_sev = 'E' iv_kontrol = 'Endeks geri gitmiş'
                  iv_aciklama = |Son endeks ({ f( cs_s-son_endeks ) }) ilk endeksten ({ f( cs_s-ilk_endeks ) }) küçük| ).
      RETURN.
    ENDIF.

    cs_s-b_tuketim = ( cs_s-son_endeks - cs_s-ilk_endeks ) * cs_s-carpan.
    IF bos( is_s = cs_s iv = `TUKETIM` ) = abap_false AND abs( cs_s-tuketim - cs_s-b_tuketim ) > mv_tol_kwh.
      bulgu_ekle( is_s = cs_s iv_sev = 'E' iv_kontrol = 'Tüketim hesabı'
                  iv_aciklama = |SAP { f( cs_s-tuketim ) } kWh, endeksten { f( cs_s-b_tuketim ) } kWh| ).
      lv_hata = abap_true.
    ENDIF.
    IF cs_s-b_tuketim = 0.
      bulgu_ekle( is_s = cs_s iv_sev = 'W' iv_kontrol = 'Anormal tüketim' iv_aciklama = 'Sıfır tüketim' ).
    ENDIF.

    " Tarifeden beklenen tutarlar
    beklenen( IMPORTING ev_neden = DATA(lv_neden) CHANGING cs_s = cs_s ).
    IF lv_neden IS NOT INITIAL.
      bulgu_ekle( is_s = cs_s iv_sev = 'E' iv_kontrol = 'Tanımsız tarife' iv_aciklama = lv_neden ).
      RETURN.
    ENDIF.

    IF kalem( is_s = cs_s iv_alan = `ENERJI`  iv_ad = `Enerji bedeli`  iv_kontrol = `Enerji ve dağıtım bedeli` ) = abap_true.
      lv_hata = abap_true.
    ENDIF.
    IF kalem( is_s = cs_s iv_alan = `DAGITIM` iv_ad = `Dağıtım bedeli` iv_kontrol = `Enerji ve dağıtım bedeli` ) = abap_true.
      lv_hata = abap_true.
    ENDIF.
    IF kalem( is_s = cs_s iv_alan = `BTV`     iv_ad = `BTV`            iv_kontrol = `BTV ve KDV` ) = abap_true.
      lv_hata = abap_true.
    ENDIF.
    IF kalem( is_s = cs_s iv_alan = `KDV`     iv_ad = `KDV`            iv_kontrol = `BTV ve KDV` ) = abap_true.
      lv_hata = abap_true.
    ENDIF.

    IF bos( is_s = cs_s iv = `TOPLAM` ) = abap_false.
      cs_s-fark = cs_s-toplam - cs_s-b_toplam.
      " Kalem hatası zaten yazıldıysa toplam farkını ayrıca yazma
      IF abs( cs_s-fark ) > mv_tol_tl AND lv_hata = abap_false.
        bulgu_ekle( is_s = cs_s iv_sev = 'E' iv_kontrol = 'Kalem toplamı'
                    iv_aciklama = |Toplam: SAP { f( cs_s-toplam ) }, beklenen { f( cs_s-b_toplam ) }| ).
      ENDIF.
    ENDIF.
  ENDMETHOD.

  "--- Tarifeden beklenen tutar (dönem içinde fiyat değiştiyse gün bazında oranlanır)
  METHOD beklenen.
    DATA: lt_t       TYPE tt_tarife,
          lv_en      TYPE ty_hp,
          lv_dag     TYPE ty_hp,
          lv_btv     TYPE ty_hp,
          lv_kdv     TYPE ty_hp,
          lv_kwh     TYPE ty_hp,
          lv_lim     TYPE ty_hp,
          lv_sen     TYPE ty_hp,
          lv_sdag    TYPE ty_hp,
          lv_sbtv    TYPE ty_hp,
          lv_bas     TYPE d,
          lv_bit     TYPE d,
          lv_tmp     TYPE d,
          lv_gun     TYPE i,
          lv_top_gun TYPE i,
          lv_sonraki TYPE i.

    CLEAR ev_neden.
    DATA(lv_key) = lcl_ayristir=>normalize( cs_s-tarife ).
    lt_t = VALUE #( FOR t IN mt_tarife WHERE ( tarife = lv_key ) ( t ) ).
    IF lt_t IS INITIAL.
      ev_neden = |"{ cs_s-tarife }" tarifesi ZFD_TARIFE tablosunda yok|.
      RETURN.
    ENDIF.
    SORT lt_t BY gecerli_bas.
    IF lt_t[ 1 ]-gecerli_bas > cs_s-donem_bas.
      ev_neden = |"{ cs_s-tarife }" için { cs_s-donem_bas DATE = USER } tarihinde geçerli fiyat yok|.
      RETURN.
    ENDIF.

    lv_top_gun = cs_s-donem_bit - cs_s-donem_bas + 1.

    LOOP AT lt_t INTO DATA(ls_t).
      lv_sonraki = sy-tabix + 1.
      " Bu fiyatın dönem içindeki geçerlilik aralığı
      lv_bas = cs_s-donem_bas.
      IF ls_t-gecerli_bas > lv_bas.
        lv_bas = ls_t-gecerli_bas.
      ENDIF.
      lv_bit = cs_s-donem_bit.
      READ TABLE lt_t INTO DATA(ls_n) INDEX lv_sonraki.
      IF sy-subrc = 0.
        lv_tmp = ls_n-gecerli_bas - 1.
        IF lv_tmp < lv_bit.
          lv_bit = lv_tmp.
        ENDIF.
      ENDIF.
      IF lv_bit < lv_bas.
        CONTINUE.
      ENDIF.

      lv_gun = lv_bit - lv_bas + 1.
      lv_kwh = cs_s-b_tuketim * lv_gun / lv_top_gun.
      lv_lim = ls_t-kademe_lim * lv_gun / lv_top_gun.

      IF ls_t-kademe_lim > 0 AND lv_kwh > lv_lim.
        lv_sen = lv_lim * ls_t-enerji_bf + ( lv_kwh - lv_lim ) * ls_t-enerji_bf2.
      ELSE.
        lv_sen = lv_kwh * ls_t-enerji_bf.
      ENDIF.
      lv_sdag = lv_kwh * ls_t-dagitim_bf.
      lv_sbtv = lv_sen * ls_t-btv_oran / 100.             " BTV matrahı: enerji bedeli

      lv_en  = lv_en  + lv_sen.
      lv_dag = lv_dag + lv_sdag.
      lv_btv = lv_btv + lv_sbtv.
      lv_kdv = lv_kdv + ( lv_sen + lv_sdag + lv_sbtv ) * ls_t-kdv_oran / 100.
    ENDLOOP.

    cs_s-b_enerji  = lv_en.
    cs_s-b_dagitim = lv_dag.
    cs_s-b_btv     = lv_btv.
    cs_s-b_kdv     = lv_kdv.
    cs_s-b_toplam  = cs_s-b_enerji + cs_s-b_dagitim + cs_s-b_btv + cs_s-b_kdv.
    cs_s-b_var     = abap_true.
  ENDMETHOD.

  METHOD kalem.
    DATA: lv_sap TYPE ty_hp,
          lv_bek TYPE ty_hp.
    FIELD-SYMBOLS: <a> TYPE any,
                   <b> TYPE any.
    IF bos( is_s = is_s iv = iv_alan ) = abap_true.
      RETURN.
    ENDIF.
    DATA(lv_b) = |B_{ iv_alan }|.
    ASSIGN COMPONENT iv_alan OF STRUCTURE is_s TO <a>.
    ASSIGN COMPONENT lv_b    OF STRUCTURE is_s TO <b>.
    lv_sap = <a>.
    lv_bek = <b>.
    IF abs( lv_sap - lv_bek ) > mv_tol_tl.
      bulgu_ekle( is_s = is_s iv_sev = 'E' iv_kontrol = iv_kontrol
                  iv_aciklama = |{ iv_ad }: SAP { f( lv_sap ) }, beklenen { f( lv_bek ) }| ).
      rv_hata = abap_true.
    ENDIF.
  ENDMETHOD.

  "--- Faturalar arası kontroller
  METHOD capraz.
    TYPES: BEGIN OF ty_gl,
             idx   TYPE i,
             deger TYPE ty_hp,
           END OF ty_gl.
    DATA lt_gl TYPE STANDARD TABLE OF ty_gl WITH EMPTY KEY.

    " Aynı fatura numarası birden fazla kez
    LOOP AT it_sonuc INTO DATA(ls) GROUP BY ( no = ls-fatura_no say = GROUP SIZE ) INTO DATA(lg).
      CHECK lg-no IS NOT INITIAL AND lg-say > 1.
      LOOP AT GROUP lg INTO DATA(lm).
        bulgu_ekle( is_s = lm iv_sev = 'E' iv_kontrol = 'Mükerrer fatura'
                    iv_aciklama = |Fatura no { lg-no } listede { lg-say } kez geçiyor| ).
      ENDLOOP.
    ENDLOOP.

    " Tesisat bazında dönem sırası
    LOOP AT it_sonuc INTO DATA(ls2) GROUP BY ls2-tesisat_no INTO DATA(lv_tes).
      CHECK lv_tes IS NOT INITIAL.
      DATA(lt_g) = VALUE tt_sonuc( FOR m IN GROUP lv_tes
                                   WHERE ( donem_bas IS NOT INITIAL AND donem_bit IS NOT INITIAL ) ( m ) ).
      SORT lt_g BY donem_bas sira.

      DO lines( lt_g ) - 1 TIMES.
        DATA(lp) = lt_g[ sy-index ].
        DATA(lc) = lt_g[ sy-index + 1 ].
        CHECK lp-fatura_no <> lc-fatura_no.
        IF lp-donem_bas = lc-donem_bas AND lp-donem_bit = lc-donem_bit.
          bulgu_ekle( is_s = lc iv_sev = 'E' iv_kontrol = 'Mükerrer fatura'
                      iv_aciklama = |Aynı tesisat ve dönem için { lp-fatura_no } numaralı fatura da var| ).
        ELSEIF lc-donem_bas <= lp-donem_bit.
          bulgu_ekle( is_s = lc iv_sev = 'E' iv_kontrol = 'Dönem çakışması'
                      iv_aciklama = |{ lp-fatura_no } ({ lp-donem_bas DATE = USER } – { lp-donem_bit DATE = USER }) ile çakışıyor| ).
        ELSEIF bos( is_s = lp iv = `SON_ENDEKS` ) = abap_false AND bos( is_s = lc iv = `ILK_ENDEKS` ) = abap_false
           AND lc-ilk_endeks <> lp-son_endeks.
          bulgu_ekle( is_s = lc iv_sev = 'W' iv_kontrol = 'Endeks sürekliliği'
                      iv_aciklama = |İlk endeks { f( lc-ilk_endeks ) }, önceki faturanın son endeksi { f( lp-son_endeks ) }| ).
        ENDIF.
      ENDDO.

      " Anormal tüketim: günlük tüketim, tesisatın diğer dönemlerinin ortancasıyla
      CLEAR lt_gl.
      LOOP AT lt_g INTO DATA(lx).
        IF lx-b_tuketim > 0 AND lx-donem_bit >= lx-donem_bas.
          APPEND VALUE #( idx = sy-tabix deger = lx-b_tuketim / ( lx-donem_bit - lx-donem_bas + 1 ) ) TO lt_gl.
        ENDIF.
      ENDLOOP.
      IF lines( lt_gl ) >= 4.
        LOOP AT lt_gl INTO DATA(lo).
          DATA(lt_d) = VALUE tt_hp( FOR o IN lt_gl WHERE ( idx <> lo-idx ) ( o-deger ) ).
          SORT lt_d BY table_line.
          DATA(lv_med) = lt_d[ lines( lt_d ) DIV 2 + 1 ].
          IF lv_med > 0 AND ( lo-deger > lv_med * mv_anom OR lo-deger < lv_med / mv_anom ).
            bulgu_ekle( is_s = lt_g[ lo-idx ] iv_sev = 'W' iv_kontrol = 'Anormal tüketim'
                        iv_aciklama = |Günlük { f( lo-deger ) } kWh, tesisatın diğer dönemlerinin ortancası { f( lv_med ) } kWh| ).
          ENDIF.
        ENDLOOP.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  "--- Bulguları faturalara işle: durum, ışık, metin, renk
  METHOD sonuclandir.
    DATA: lt_b     TYPE SORTED TABLE OF ty_bulgu WITH NON-UNIQUE KEY sira,
          lv_metin TYPE string,
          lv_sev   TYPE char1,
          lv_bn    TYPE string,
          lv_a     TYPE ty_hp,
          lv_b     TYPE ty_hp.
    FIELD-SYMBOLS: <a> TYPE any,
                   <b> TYPE any.

    lt_b = mt_bulgu.

    LOOP AT ct_sonuc ASSIGNING FIELD-SYMBOL(<s>).
      CLEAR: lv_metin, <s>-bulgu_say, <s>-t_color.
      lv_sev = 'S'.
      LOOP AT lt_b INTO DATA(lb) WHERE sira = <s>-sira.
        <s>-bulgu_say = <s>-bulgu_say + 1.
        IF lb-seviye = 'E'.
          lv_sev = 'E'.
        ELSEIF lv_sev <> 'E'.
          lv_sev = 'W'.
        ENDIF.
        lv_metin = COND #( WHEN lv_metin IS INITIAL THEN condense( lb-aciklama )
                           ELSE |{ lv_metin } \| { condense( lb-aciklama ) }| ).
      ENDLOOP.
      <s>-bulgular = lv_metin.

      CASE lv_sev.
        WHEN 'E'.
          <s>-isik = icon_led_red.    <s>-durum = 'Hatalı'. <s>-oncelik = 1.
          renk( EXPORTING iv_alan = 'DURUM' iv_col = 6 CHANGING ct = <s>-t_color ).
        WHEN 'W'.
          <s>-isik = icon_led_yellow. <s>-durum = 'Uyarı'.  <s>-oncelik = 2.
          renk( EXPORTING iv_alan = 'DURUM' iv_col = 3 CHANGING ct = <s>-t_color ).
        WHEN OTHERS.
          <s>-isik = icon_led_green.  <s>-durum = 'Doğru'.  <s>-oncelik = 3.
      ENDCASE.

      " Farklı çıkan hücreleri kırmızıya boya
      IF bos( is_s = <s> iv = `TUKETIM` ) = abap_false AND <s>-b_tuketim IS NOT INITIAL
         AND abs( <s>-tuketim - <s>-b_tuketim ) > mv_tol_kwh.
        renk( EXPORTING iv_alan = 'TUKETIM'   iv_col = 6 CHANGING ct = <s>-t_color ).
        renk( EXPORTING iv_alan = 'B_TUKETIM' iv_col = 6 CHANGING ct = <s>-t_color ).
      ENDIF.
      IF <s>-b_var = abap_true.
        LOOP AT VALUE string_table( ( `ENERJI` ) ( `DAGITIM` ) ( `BTV` ) ( `KDV` ) ( `TOPLAM` ) ) INTO DATA(lv_k).
          CHECK bos( is_s = <s> iv = lv_k ) = abap_false.
          lv_bn = |B_{ lv_k }|.
          ASSIGN COMPONENT lv_k  OF STRUCTURE <s> TO <a>.
          ASSIGN COMPONENT lv_bn OF STRUCTURE <s> TO <b>.
          lv_a = <a>.
          lv_b = <b>.
          IF abs( lv_a - lv_b ) > mv_tol_tl.
            renk( EXPORTING iv_alan = lv_k  iv_col = 6 CHANGING ct = <s>-t_color ).
            renk( EXPORTING iv_alan = lv_bn iv_col = 6 CHANGING ct = <s>-t_color ).
          ENDIF.
        ENDLOOP.
        IF abs( <s>-fark ) > mv_tol_tl.
          renk( EXPORTING iv_alan = 'FARK' iv_col = 6 CHANGING ct = <s>-t_color ).
        ENDIF.
      ENDIF.
    ENDLOOP.

    LOOP AT mt_bulgu ASSIGNING FIELD-SYMBOL(<bl>).
      <bl>-durum = COND #( WHEN <bl>-seviye = 'E' THEN 'Hata' ELSE 'Uyarı' ).
    ENDLOOP.
  ENDMETHOD.

  METHOD bos.
    rv = xsdbool( is_s-eksik CS |;{ iv };| ).
  ENDMETHOD.

  METHOD bulgu_ekle.
    APPEND VALUE #( sira       = is_s-sira
                    fatura_no  = is_s-fatura_no
                    tesisat_no = is_s-tesisat_no
                    seviye     = iv_sev
                    kontrol    = iv_kontrol
                    aciklama   = iv_aciklama
                    isik       = COND #( WHEN iv_sev = 'E' THEN icon_led_red ELSE icon_led_yellow ) )
           TO mt_bulgu.
  ENDMETHOD.

  METHOD renk.
    APPEND VALUE #( fname = iv_alan color = VALUE #( col = iv_col int = 0 inv = 0 ) ) TO ct.
  ENDMETHOD.

  METHOD f.
    rv = |{ iv DECIMALS = 2 NUMBER = USER }|.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
* Rapor (SALV)
*----------------------------------------------------------------------*
CLASS lcl_rapor DEFINITION FINAL.
  PUBLIC SECTION.
    METHODS constructor IMPORTING it_sonuc   TYPE tt_sonuc
                                  it_bulgu   TYPE tt_bulgu
                                  iv_sorunlu TYPE abap_bool.
    METHODS goster_ozet.
    METHODS goster_bulgular.
  PRIVATE SECTION.
    DATA: mt_sonuc TYPE tt_sonuc,
          mt_bulgu TYPE tt_bulgu,
          mo_alv   TYPE REF TO cl_salv_table,
          mv_top   TYPE i,
          mv_hata  TYPE i,
          mv_uyari TYPE i,
          mv_fark  TYPE ty_tl.
    METHODS:
      baslik RETURNING VALUE(ro) TYPE REF TO cl_salv_form_layout_grid,
      genel  IMPORTING io_alv TYPE REF TO cl_salv_table iv_handle TYPE slis_handl,
      kolon  IMPORTING io_cols    TYPE REF TO cl_salv_columns_table
                       iv_ad      TYPE lvc_fname
                       iv_metin   TYPE string    OPTIONAL
                       iv_gizli   TYPE abap_bool DEFAULT abap_false
                       iv_ikon    TYPE abap_bool DEFAULT abap_false
                       iv_hotspot TYPE abap_bool DEFAULT abap_false
                       iv_sifir   TYPE abap_bool DEFAULT abap_true,
      detay  IMPORTING iv_satir TYPE i,
      on_link FOR EVENT link_click   OF cl_salv_events_table IMPORTING row column,
      on_dbl  FOR EVENT double_click OF cl_salv_events_table IMPORTING row column.
ENDCLASS.

CLASS lcl_rapor IMPLEMENTATION.

  METHOD constructor.
    mt_sonuc = it_sonuc.
    mt_bulgu = it_bulgu.
    mv_top   = lines( mt_sonuc ).
    mv_hata  = REDUCE i( INIT n = 0 FOR s IN mt_sonuc WHERE ( oncelik = 1 ) NEXT n = n + 1 ).
    mv_uyari = REDUCE i( INIT n = 0 FOR s IN mt_sonuc WHERE ( oncelik = 2 ) NEXT n = n + 1 ).
    mv_fark  = REDUCE ty_tl( INIT t = CONV ty_tl( 0 ) FOR s IN mt_sonuc WHERE ( oncelik = 1 )
                             NEXT t = t + abs( s-fark ) ).
    IF iv_sorunlu = abap_true.
      DELETE mt_sonuc WHERE oncelik = 3.
    ENDIF.
    SORT mt_sonuc BY oncelik tesisat_no donem_bas.
    SORT mt_bulgu BY seviye tesisat_no fatura_no.
  ENDMETHOD.

  METHOD goster_ozet.
    TRY.
        cl_salv_table=>factory( IMPORTING r_salv_table = mo_alv CHANGING t_table = mt_sonuc ).
      CATCH cx_salv_msg INTO DATA(lx).
        DATA(lv_m) = lx->get_text( ).
        MESSAGE lv_m TYPE 'I'.
        RETURN.
    ENDTRY.

    genel( io_alv = mo_alv iv_handle = 'OZET' ).
    DATA(lo_cols) = mo_alv->get_columns( ).
    TRY.
        lo_cols->set_color_column( 'T_COLOR' ).
      CATCH cx_salv_data_error.
    ENDTRY.

    kolon( io_cols = lo_cols iv_ad = 'ISIK'       iv_metin = `Durum` iv_ikon = abap_true ).
    kolon( io_cols = lo_cols iv_ad = 'DURUM'      iv_metin = `Sonuç` ).
    kolon( io_cols = lo_cols iv_ad = 'ONCELIK'    iv_gizli = abap_true ).
    kolon( io_cols = lo_cols iv_ad = 'SIRA'       iv_gizli = abap_true ).
    kolon( io_cols = lo_cols iv_ad = 'EKSIK'      iv_gizli = abap_true ).
    kolon( io_cols = lo_cols iv_ad = 'B_VAR'      iv_gizli = abap_true ).
    kolon( io_cols = lo_cols iv_ad = 'FATURA_NO'  iv_metin = `Fatura no` iv_hotspot = abap_true ).
    kolon( io_cols = lo_cols iv_ad = 'TESISAT_NO' iv_metin = `Tesisat` ).
    kolon( io_cols = lo_cols iv_ad = 'TARIFE'     iv_metin = `Tarife` ).
    kolon( io_cols = lo_cols iv_ad = 'DONEM_BAS'  iv_metin = `Dönem başı` ).
    kolon( io_cols = lo_cols iv_ad = 'DONEM_BIT'  iv_metin = `Dönem sonu` ).
    kolon( io_cols = lo_cols iv_ad = 'ILK_ENDEKS' iv_metin = `İlk endeks` ).
    kolon( io_cols = lo_cols iv_ad = 'SON_ENDEKS' iv_metin = `Son endeks` ).
    kolon( io_cols = lo_cols iv_ad = 'CARPAN'     iv_metin = `Çarpan` ).
    kolon( io_cols = lo_cols iv_ad = 'TUKETIM'    iv_metin = `SAP kWh` ).
    kolon( io_cols = lo_cols iv_ad = 'B_TUKETIM'  iv_metin = `Hesap kWh` ).
    kolon( io_cols = lo_cols iv_ad = 'ENERJI'     iv_metin = `SAP enerji` ).
    kolon( io_cols = lo_cols iv_ad = 'B_ENERJI'   iv_metin = `Hesap enerji` ).
    kolon( io_cols = lo_cols iv_ad = 'DAGITIM'    iv_metin = `SAP dağıtım` ).
    kolon( io_cols = lo_cols iv_ad = 'B_DAGITIM'  iv_metin = `Hesap dağıtım` ).
    kolon( io_cols = lo_cols iv_ad = 'BTV'        iv_metin = `SAP BTV` ).
    kolon( io_cols = lo_cols iv_ad = 'B_BTV'      iv_metin = `Hesap BTV` ).
    kolon( io_cols = lo_cols iv_ad = 'KDV'        iv_metin = `SAP KDV` ).
    kolon( io_cols = lo_cols iv_ad = 'B_KDV'      iv_metin = `Hesap KDV` ).
    kolon( io_cols = lo_cols iv_ad = 'TOPLAM'     iv_metin = `SAP toplam` ).
    kolon( io_cols = lo_cols iv_ad = 'B_TOPLAM'   iv_metin = `Hesap toplam` ).
    kolon( io_cols = lo_cols iv_ad = 'FARK'       iv_metin = `Fark TL` ).
    kolon( io_cols = lo_cols iv_ad = 'BULGU_SAY'  iv_metin = `Bulgu sayısı` ).
    kolon( io_cols = lo_cols iv_ad = 'BULGULAR'   iv_metin = `Bulgular` ).

    " SAP ve hesaplanan değerler yan yana
    DATA(lt_sira) = VALUE string_table(
      ( `ISIK` ) ( `DURUM` ) ( `FATURA_NO` ) ( `TESISAT_NO` ) ( `TARIFE` ) ( `DONEM_BAS` ) ( `DONEM_BIT` )
      ( `ILK_ENDEKS` ) ( `SON_ENDEKS` ) ( `CARPAN` ) ( `TUKETIM` ) ( `B_TUKETIM` ) ( `ENERJI` ) ( `B_ENERJI` )
      ( `DAGITIM` ) ( `B_DAGITIM` ) ( `BTV` ) ( `B_BTV` ) ( `KDV` ) ( `B_KDV` ) ( `TOPLAM` ) ( `B_TOPLAM` )
      ( `FARK` ) ( `BULGU_SAY` ) ( `BULGULAR` ) ).
    LOOP AT lt_sira INTO DATA(lv_c).
      lo_cols->set_column_position( columnname = CONV #( lv_c ) position = sy-tabix ).
    ENDLOOP.

    TRY.
        mo_alv->get_aggregations( )->add_aggregation( columnname = 'FARK' ).
      CATCH cx_salv_data_error cx_salv_not_found cx_salv_existing.
    ENDTRY.

    DATA(lo_ev) = mo_alv->get_event( ).
    SET HANDLER on_link on_dbl FOR lo_ev.

    mo_alv->display( ).
  ENDMETHOD.

  METHOD goster_bulgular.
    TRY.
        cl_salv_table=>factory( IMPORTING r_salv_table = mo_alv CHANGING t_table = mt_bulgu ).
      CATCH cx_salv_msg INTO DATA(lx).
        DATA(lv_m) = lx->get_text( ).
        MESSAGE lv_m TYPE 'I'.
        RETURN.
    ENDTRY.

    genel( io_alv = mo_alv iv_handle = 'BULG' ).
    DATA(lo_cols) = mo_alv->get_columns( ).
    kolon( io_cols = lo_cols iv_ad = 'ISIK'       iv_metin = `Seviye` iv_ikon = abap_true ).
    kolon( io_cols = lo_cols iv_ad = 'DURUM'      iv_metin = `Tür` ).
    kolon( io_cols = lo_cols iv_ad = 'SIRA'       iv_gizli = abap_true ).
    kolon( io_cols = lo_cols iv_ad = 'SEVIYE'     iv_gizli = abap_true ).
    kolon( io_cols = lo_cols iv_ad = 'FATURA_NO'  iv_metin = `Fatura no` ).
    kolon( io_cols = lo_cols iv_ad = 'TESISAT_NO' iv_metin = `Tesisat` ).
    kolon( io_cols = lo_cols iv_ad = 'KONTROL'    iv_metin = `Kontrol` ).
    kolon( io_cols = lo_cols iv_ad = 'ACIKLAMA'   iv_metin = `Açıklama` ).
    mo_alv->display( ).
  ENDMETHOD.

  METHOD genel.
    io_alv->get_functions( )->set_all( abap_true ).
    io_alv->get_columns( )->set_optimize( abap_true ).
    DATA(lo_d) = io_alv->get_display_settings( ).
    lo_d->set_striped_pattern( abap_true ).
    lo_d->set_list_header( 'Elektrik faturası kontrol raporu' ).
    DATA(lo_l) = io_alv->get_layout( ).
    lo_l->set_key( VALUE salv_s_layout_key( report = sy-repid handle = iv_handle ) ).
    lo_l->set_save_restriction( if_salv_c_layout=>restrict_none ).
    lo_l->set_default( abap_true ).
    io_alv->set_top_of_list( baslik( ) ).
    io_alv->set_top_of_list_print( baslik( ) ).
  ENDMETHOD.

  METHOD baslik.
    DATA lv_yuzde TYPE p LENGTH 5 DECIMALS 1.
    IF mv_top > 0.
      lv_yuzde = mv_hata * 100 / mv_top.
    ENDIF.
    ro = NEW #( ).
    ro->create_header_information( row = 1 column = 1 text = 'Elektrik faturası kontrol raporu' ).
    ro->create_label( row = 2 column = 1 text = 'Kontrol edilen fatura' ).
    ro->create_text(  row = 2 column = 2 text = |{ mv_top NUMBER = USER }| ).
    ro->create_label( row = 3 column = 1 text = 'Hatalı fatura' ).
    ro->create_text(  row = 3 column = 2 text = |{ mv_hata NUMBER = USER }  (%{ lv_yuzde NUMBER = USER })| ).
    ro->create_label( row = 4 column = 1 text = 'Uyarılı fatura' ).
    ro->create_text(  row = 4 column = 2 text = |{ mv_uyari NUMBER = USER }| ).
    ro->create_label( row = 5 column = 1 text = 'Toplam tutar farkı' ).
    ro->create_text(  row = 5 column = 2 text = |{ mv_fark NUMBER = USER } TL| ).
    ro->create_label( row = 6 column = 1 text = 'Çalıştıran' ).
    ro->create_text(  row = 6 column = 2 text = |{ sy-uname }, { sy-datum DATE = USER } { sy-uzeit TIME = USER }| ).
  ENDMETHOD.

  METHOD kolon.
    TRY.
        DATA(lo_c) = CAST cl_salv_column_table( io_cols->get_column( iv_ad ) ).
        IF iv_gizli = abap_true.
          lo_c->set_technical( abap_true ).
          RETURN.
        ENDIF.
        IF iv_metin IS NOT INITIAL.
          lo_c->set_short_text(  CONV scrtext_s( iv_metin ) ).
          lo_c->set_medium_text( CONV scrtext_m( iv_metin ) ).
          lo_c->set_long_text(   CONV scrtext_l( iv_metin ) ).
        ENDIF.
        IF iv_ikon = abap_true.
          lo_c->set_icon( abap_true ).
        ENDIF.
        IF iv_hotspot = abap_true.
          lo_c->set_cell_type( if_salv_c_cell_type=>hotspot ).
        ENDIF.
        IF iv_sifir = abap_false.
          lo_c->set_zero( abap_false ).
        ENDIF.
      CATCH cx_salv_not_found.
    ENDTRY.
  ENDMETHOD.

  METHOD on_link.
    IF column = 'FATURA_NO'.
      detay( row ).
    ENDIF.
  ENDMETHOD.

  METHOD on_dbl.
    detay( row ).
  ENDMETHOD.

  "--- Bir faturanın kalem kalem karşılaştırması ve bulguları
  METHOD detay.
    TYPES: BEGIN OF ty_det,
             isik     TYPE icon_d,
             tur      TYPE char10,
             aciklama TYPE char255,
             sap      TYPE ty_tl,
             hesap    TYPE ty_tl,
             fark     TYPE ty_tl,
           END OF ty_det.
    DATA lt_det TYPE STANDARD TABLE OF ty_det WITH EMPTY KEY.

    READ TABLE mt_sonuc INTO DATA(ls) INDEX iv_satir.
    IF sy-subrc <> 0.
      RETURN.
    ENDIF.

    lt_det = VALUE #(
      ( tur = 'Endeks' aciklama = |{ ls-ilk_endeks NUMBER = USER } → { ls-son_endeks NUMBER = USER }, çarpan { ls-carpan NUMBER = USER }| )
      ( tur = 'Kalem' aciklama = 'Tüketim (kWh)'  sap = ls-tuketim hesap = ls-b_tuketim fark = ls-tuketim - ls-b_tuketim )
      ( tur = 'Kalem' aciklama = 'Enerji bedeli'  sap = ls-enerji  hesap = ls-b_enerji  fark = ls-enerji  - ls-b_enerji )
      ( tur = 'Kalem' aciklama = 'Dağıtım bedeli' sap = ls-dagitim hesap = ls-b_dagitim fark = ls-dagitim - ls-b_dagitim )
      ( tur = 'Kalem' aciklama = 'BTV'            sap = ls-btv     hesap = ls-b_btv     fark = ls-btv     - ls-b_btv )
      ( tur = 'Kalem' aciklama = 'KDV'            sap = ls-kdv     hesap = ls-b_kdv     fark = ls-kdv     - ls-b_kdv )
      ( tur = 'Kalem' aciklama = 'Toplam'         sap = ls-toplam  hesap = ls-b_toplam  fark = ls-toplam  - ls-b_toplam ) ).

    LOOP AT mt_bulgu INTO DATA(lb) WHERE sira = ls-sira.
      APPEND VALUE #( isik = lb-isik tur = lb-durum aciklama = |{ condense( lb-kontrol ) }: { condense( lb-aciklama ) }| )
             TO lt_det.
    ENDLOOP.

    TRY.
        cl_salv_table=>factory( IMPORTING r_salv_table = DATA(lo_p) CHANGING t_table = lt_det ).
        DATA(lo_cols) = lo_p->get_columns( ).
        lo_cols->set_optimize( abap_true ).
        kolon( io_cols = lo_cols iv_ad = 'ISIK'     iv_metin = `` iv_ikon = abap_true ).
        kolon( io_cols = lo_cols iv_ad = 'TUR'      iv_metin = `Tür` ).
        kolon( io_cols = lo_cols iv_ad = 'ACIKLAMA' iv_metin = `Açıklama` ).
        kolon( io_cols = lo_cols iv_ad = 'SAP'      iv_metin = `SAP` iv_sifir = abap_false ).
        kolon( io_cols = lo_cols iv_ad = 'HESAP'    iv_metin = `Hesaplanan` iv_sifir = abap_false ).
        kolon( io_cols = lo_cols iv_ad = 'FARK'     iv_metin = `Fark` iv_sifir = abap_false ).
        lo_p->get_display_settings( )->set_list_header(
          CONV #( |Fatura { ls-fatura_no } · Tesisat { ls-tesisat_no } · { ls-durum }| ) ).
        lo_p->set_screen_popup( start_column = 5 end_column = 150 start_line = 3 end_line = 22 ).
        lo_p->display( ).
      CATCH cx_salv_msg.
    ENDTRY.
  ENDMETHOD.

ENDCLASS.

*----------------------------------------------------------------------*
* Olaylar
*----------------------------------------------------------------------*
INITIALIZATION.
  gv_t1 = 'Veri kaynağı'.
  gv_t2 = 'Kontrol ayarları'.
  gv_t3 = 'Liste'.

AT SELECTION-SCREEN OUTPUT.
  LOOP AT SCREEN.
    CASE screen-group1.
      WHEN 'DOS'. screen-active = COND #( WHEN p_rdos = abap_true THEN '1' ELSE '0' ).
      WHEN 'SUN'. screen-active = COND #( WHEN p_rsun = abap_true THEN '1' ELSE '0' ).
      WHEN 'ISU'. screen-active = COND #( WHEN p_risu = abap_true THEN '1' ELSE '0' ).
      WHEN OTHERS. CONTINUE.
    ENDCASE.
    MODIFY SCREEN.
  ENDLOOP.

AT SELECTION-SCREEN ON VALUE-REQUEST FOR p_file.
  DATA: gt_dosya TYPE filetable,
        gv_rc    TYPE i.
  cl_gui_frontend_services=>file_open_dialog(
    EXPORTING  window_title = 'Fatura dosyasını seçin'
               file_filter  = 'Excel (*.xlsx)|*.xlsx|CSV (*.csv)|*.csv|'
    CHANGING   file_table   = gt_dosya
               rc           = gv_rc
    EXCEPTIONS OTHERS       = 1 ).
  IF sy-subrc = 0 AND gv_rc > 0.
    p_file = gt_dosya[ 1 ]-filename.
  ENDIF.

AT SELECTION-SCREEN.
  IF sscrfields-ucomm = 'ONLI' OR sscrfields-ucomm = 'SJOB' OR sscrfields-ucomm = 'PRIN'.
    IF p_rdos = abap_true AND p_file IS INITIAL.
      MESSAGE 'Fatura dosyasını seçin' TYPE 'E'.
    ELSEIF p_rsun = abap_true AND p_sfile IS INITIAL.
      MESSAGE 'Sunucu dosya yolunu girin' TYPE 'E'.
    ENDIF.
  ENDIF.

START-OF-SELECTION.
  DATA: go_okuyucu TYPE REF TO lif_okuyucu,
        gt_tarife  TYPE tt_tarife.

  TRY.
      CASE abap_true.
        WHEN p_rdos. go_okuyucu = NEW lcl_dosya_okuyucu( CONV #( p_file ) ).
        WHEN p_rsun. go_okuyucu = NEW lcl_sunucu_okuyucu( CONV #( p_sfile ) ).
        WHEN p_risu. go_okuyucu = NEW lcl_isu_okuyucu( ).
      ENDCASE.

      DATA(gt_fatura) = go_okuyucu->oku( ).
      IF gt_fatura IS INITIAL.
        MESSAGE 'Kontrol edilecek fatura bulunamadı' TYPE 'S' DISPLAY LIKE 'W'.
        RETURN.
      ENDIF.

      SELECT * FROM zfd_tarife INTO TABLE @gt_tarife.
      IF gt_tarife IS INITIAL.
        MESSAGE 'ZFD_TARIFE tablosunda fiyat yok (SM30 ile girin)' TYPE 'S' DISPLAY LIKE 'E'.
        RETURN.
      ENDIF.

      DATA(go_kontrol) = NEW lcl_kontrol( it_tarife  = gt_tarife
                                          iv_tol_tl  = p_toltl
                                          iv_tol_kwh = p_tolk
                                          iv_anom    = p_anom ).
      DATA(gt_sonuc) = go_kontrol->calistir( gt_fatura ).

      DATA(go_rapor) = NEW lcl_rapor( it_sonuc   = gt_sonuc
                                      it_bulgu   = go_kontrol->mt_bulgu
                                      iv_sorunlu = p_hata ).
      IF p_lblg = abap_true.
        go_rapor->goster_bulgular( ).
      ELSE.
        go_rapor->goster_ozet( ).
      ENDIF.

    CATCH lcx_hata INTO DATA(gx_hata).
      DATA(gv_mesaj) = gx_hata->get_text( ).
      MESSAGE gv_mesaj TYPE 'S' DISPLAY LIKE 'E'.
  ENDTRY.
