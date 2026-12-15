*&---------------------------------------------------------------------*
*& Report ZFD_TARIFE_BAKIM
*&---------------------------------------------------------------------*
*& ZFD_TARIFE tarife fiyatları bakımı (SM30 yerine)
*&
*& Düzenlenebilir ALV ile satır ekleme, değiştirme, kopyalama ve silme.
*& Kaydetmeden önce satırlar kontrol edilir, özet gösterilip onay alınır.
*& Değiştirme modunda tablo kilitlenir (E_TABLE), aynı anda tek kişi
*& değiştirebilir; kilit alınamazsa görüntüleme modunda açılır.
*&
*& Tarife kodları ZFD_FATURA_KONTROL ile aynı kuralla saklanır:
*& Türkçe harfler sadeleşir, büyük harfe çevrilir, harf/rakam dışı
*& karakterler atılır (ör. "Ticarethane-1" -> "TICARETHANE1").
*&
*& Yetki : S_TABU_DIS (yetki grubu &NC&) veya S_TABU_NAM (ZFD_TARIFE)
*&         görüntüleme ACTVT 03, değiştirme ACTVT 02
*& Not   : SM30'dan farklı olarak değişiklikler taşıma talebine
*&         yazılmaz; fiyatlar her sistemde ayrı girilir.
*&---------------------------------------------------------------------*
REPORT zfd_tarife_bakim.

*----------------------------------------------------------------------*
* Tipler
*----------------------------------------------------------------------*
TYPES: tt_tarife   TYPE STANDARD TABLE OF zfd_tarife WITH EMPTY KEY,
       ty_r_tarife TYPE RANGE OF zfd_tarife-tarife.

TYPES: BEGIN OF ty_hata,
         satir TYPE i,
         mesaj TYPE c LENGTH 150,
       END OF ty_hata,
       tt_hata TYPE STANDARD TABLE OF ty_hata WITH EMPTY KEY.

DATA gv_tarife TYPE zfd_tarife-tarife.

*----------------------------------------------------------------------*
* Seçim ekranı
*----------------------------------------------------------------------*
SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE gv_t1.
  SELECT-OPTIONS s_tar FOR gv_tarife.
  PARAMETERS p_degis AS CHECKBOX DEFAULT 'X'.
SELECTION-SCREEN END OF BLOCK b1.

*----------------------------------------------------------------------*
* Bakım
*----------------------------------------------------------------------*
CLASS lcl_bakim DEFINITION FINAL.
  PUBLIC SECTION.
    CONSTANTS: c_tablo TYPE tabname VALUE 'ZFD_TARIFE',
               c_grup  TYPE c LENGTH 4 VALUE '&NC&'.

    CLASS-METHODS normalize IMPORTING iv        TYPE csequence
                            RETURNING VALUE(rv) TYPE string.

    METHODS constructor IMPORTING it_tarife TYPE ty_r_tarife
                                  iv_degis  TYPE abap_bool.
    METHODS calistir.
    METHODS komut IMPORTING iv_ucomm TYPE sy-ucomm
                  CHANGING  cs_sec   TYPE slis_selfield.

  PRIVATE SECTION.
    DATA: mt_secim TYPE ty_r_tarife,
          mv_degis TYPE abap_bool,
          mt_veri  TYPE tt_tarife,
          mt_orj   TYPE tt_tarife.

    METHODS yetkili IMPORTING iv_actvt     TYPE char2
                    RETURNING VALUE(rv)    TYPE abap_bool.
    METHODS kilitle RETURNING VALUE(rv) TYPE abap_bool.
    METHODS kilit_ac.
    METHODS oku.
    METHODS goster.
    METHODS alan_katalogu RETURNING VALUE(rt) TYPE lvc_t_fcat.
    METHODS grid_esitle.
    METHODS siralanmis IMPORTING it        TYPE tt_tarife
                       RETURNING VALUE(rt) TYPE tt_tarife.
    METHODS degisti RETURNING VALUE(rv) TYPE abap_bool.
    METHODS kontrol_et RETURNING VALUE(rt_hata) TYPE tt_hata.
    METHODS hata_goster IMPORTING it_hata TYPE tt_hata.
    METHODS kaydet RETURNING VALUE(rv) TYPE abap_bool.
    METHODS cikis_sor RETURNING VALUE(rv_cik) TYPE abap_bool.
ENDCLASS.

CLASS lcl_bakim IMPLEMENTATION.

  "--- ZFD_FATURA_KONTROL'deki lcl_ayristir=>normalize ile aynı kural
  METHOD normalize.
    rv = iv.
    TRANSLATE rv USING 'ÇCĞGİIÖOŞSÜUçcğgıiöoşsüu'.
    rv = to_upper( rv ).
    REPLACE ALL OCCURRENCES OF REGEX '[^A-Z0-9]' IN rv WITH ``.
  ENDMETHOD.

  METHOD constructor.
    mt_secim = it_tarife.
    mv_degis = iv_degis.
  ENDMETHOD.

  METHOD calistir.
    IF yetkili( '03' ) = abap_false.
      MESSAGE 'ZFD_TARIFE tablosunu görüntüleme yetkiniz yok' TYPE 'S' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.

    IF mv_degis = abap_true.
      IF yetkili( '02' ) = abap_false.
        MESSAGE 'Değiştirme yetkiniz yok, görüntüleme modunda açıldı' TYPE 'S' DISPLAY LIKE 'W'.
        mv_degis = abap_false.
      ELSEIF kilitle( ) = abap_false.
        mv_degis = abap_false.
      ENDIF.
    ENDIF.

    oku( ).

    " Kaydedilmemiş değişiklikle çıkılırsa sorulur; "listeye dön" denirse liste yeniden açılır
    DO.
      goster( ).
      IF mv_degis = abap_false OR degisti( ) = abap_false.
        EXIT.
      ENDIF.
      IF cikis_sor( ) = abap_true.
        EXIT.
      ENDIF.
    ENDDO.

    IF mv_degis = abap_true.
      kilit_ac( ).
    ENDIF.
  ENDMETHOD.

  "--- SM30 ile aynı sıra: önce yetki grubu, sonra tablo adı
  METHOD yetkili.
    AUTHORITY-CHECK OBJECT 'S_TABU_DIS'
      ID 'ACTVT'    FIELD iv_actvt
      ID 'DICBERCL' FIELD c_grup.
    IF sy-subrc = 0.
      rv = abap_true.
      RETURN.
    ENDIF.
    AUTHORITY-CHECK OBJECT 'S_TABU_NAM'
      ID 'ACTVT' FIELD iv_actvt
      ID 'TABLE' FIELD c_tablo.
    rv = boolc( sy-subrc = 0 ).
  ENDMETHOD.

  "--- _scope 1: kilit COMMIT WORK'te düşmez, kilit_ac'a kadar kalır
  METHOD kilitle.
    CALL FUNCTION 'ENQUEUE_E_TABLE'
      EXPORTING
        mode_rstable   = 'E'
        tabname        = c_tablo
        _scope         = '1'
      EXCEPTIONS
        foreign_lock   = 1
        system_failure = 2
        OTHERS         = 3.
    CASE sy-subrc.
      WHEN 0.
        rv = abap_true.
      WHEN 1.
        MESSAGE |Tablo { sy-msgv1 } kullanıcısında kilitli, görüntüleme modunda açıldı| TYPE 'S' DISPLAY LIKE 'W'.
      WHEN OTHERS.
        MESSAGE 'Tablo kilitlenemedi, görüntüleme modunda açıldı' TYPE 'S' DISPLAY LIKE 'W'.
    ENDCASE.
  ENDMETHOD.

  METHOD kilit_ac.
    CALL FUNCTION 'DEQUEUE_E_TABLE'
      EXPORTING
        mode_rstable = 'E'
        tabname      = c_tablo
        _scope       = '1'.
  ENDMETHOD.

  METHOD oku.
    SELECT * FROM zfd_tarife INTO TABLE @mt_veri
      WHERE tarife IN @mt_secim
      ORDER BY tarife, gecerli_bas.
    mt_orj = mt_veri.
  ENDMETHOD.

  METHOD goster.
    DATA: lt_fcat   TYPE lvc_t_fcat,
          ls_layout TYPE lvc_s_layo,
          ls_ayar   TYPE lvc_s_glay,
          lt_exit   TYPE slis_t_event_exit,
          lv_baslik TYPE lvc_title.

    lt_fcat = alan_katalogu( ).
    ls_layout-zebra      = abap_true.
    ls_layout-cwidth_opt = abap_true.
    ls_layout-sel_mode   = 'A'.
    " Her komutta ekrandaki değişiklikler iç tabloya alınır
    ls_ayar-edt_cll_cb = abap_true.
    " Çıkış tuşlarında önce KOMUT çağrılır: ekrandaki son girişler kaybolmasın
    lt_exit = VALUE #( ( ucomm = '&F03' before = abap_true )
                       ( ucomm = '&F15' before = abap_true )
                       ( ucomm = '&F12' before = abap_true ) ).
    lv_baslik = COND #( WHEN mv_degis = abap_true
                        THEN |ZFD_TARIFE tarife fiyatları – değiştir ({ lines( mt_veri ) } kayıt)|
                        ELSE |ZFD_TARIFE tarife fiyatları – görüntüle ({ lines( mt_veri ) } kayıt)| ).

    CALL FUNCTION 'REUSE_ALV_GRID_DISPLAY_LVC'
      EXPORTING
        i_callback_program      = sy-repid
        i_callback_user_command = 'KOMUT'
        i_grid_title            = lv_baslik
        i_grid_settings         = ls_ayar
        is_layout_lvc           = ls_layout
        it_fieldcat_lvc         = lt_fcat
        it_event_exit           = lt_exit
      TABLES
        t_outtab                = mt_veri
      EXCEPTIONS
        program_error           = 1
        OTHERS                  = 2.
    IF sy-subrc <> 0.
      MESSAGE 'Liste gösterilemedi' TYPE 'S' DISPLAY LIKE 'E'.
    ENDIF.
  ENDMETHOD.

  METHOD alan_katalogu.
    CALL FUNCTION 'LVC_FIELDCATALOG_MERGE'
      EXPORTING
        i_structure_name       = c_tablo
      CHANGING
        ct_fieldcat            = rt
      EXCEPTIONS
        inconsistent_interface = 1
        program_error          = 2
        OTHERS                 = 3.
    IF sy-subrc <> 0.
      CLEAR rt.
      RETURN.
    ENDIF.

    LOOP AT rt ASSIGNING FIELD-SYMBOL(<f>).
      IF <f>-fieldname = 'MANDT'.
        <f>-tech = abap_true.
        CONTINUE.
      ENDIF.
      <f>-edit = mv_degis.
      <f>-coltext = SWITCH #( <f>-fieldname
                      WHEN 'TARIFE'      THEN 'Tarife'
                      WHEN 'GECERLI_BAS' THEN 'Geçerli başlangıç'
                      WHEN 'ENERJI_BF'   THEN 'Enerji TL/kWh'
                      WHEN 'KADEME_LIM'  THEN 'Kademe limiti kWh'
                      WHEN 'ENERJI_BF2'  THEN 'Kademe üstü TL/kWh'
                      WHEN 'DAGITIM_BF'  THEN 'Dağıtım TL/kWh'
                      WHEN 'BTV_ORAN'    THEN 'BTV %'
                      WHEN 'KDV_ORAN'    THEN 'KDV %'
                      WHEN 'ACIKLAMA'    THEN 'Açıklama'
                      ELSE <f>-coltext ).
      <f>-scrtext_s = <f>-scrtext_m = <f>-scrtext_l = <f>-reptext = <f>-coltext.
    ENDLOOP.
  ENDMETHOD.

  "--- Ekrandaki girişleri iç tabloya al, mandantı tamamla
  METHOD grid_esitle.
    DATA lo_grid TYPE REF TO cl_gui_alv_grid.

    CALL FUNCTION 'GET_GLOBALS_FROM_SLVC_FULLSCR'
      IMPORTING
        e_grid = lo_grid.
    IF lo_grid IS BOUND.
      lo_grid->check_changed_data( ).
    ENDIF.
    LOOP AT mt_veri ASSIGNING FIELD-SYMBOL(<v>).
      <v>-mandt = sy-mandt.
    ENDLOOP.
  ENDMETHOD.

  METHOD komut.
    grid_esitle( ).
    IF iv_ucomm = '&DATA_SAVE' AND mv_degis = abap_true.
      kaydet( ).
      cs_sec-refresh = abap_true.
    ENDIF.
  ENDMETHOD.

  METHOD siralanmis.
    rt = it.
    SORT rt BY tarife gecerli_bas enerji_bf kademe_lim enerji_bf2 dagitim_bf btv_oran kdv_oran aciklama.
  ENDMETHOD.

  METHOD degisti.
    rv = boolc( siralanmis( mt_veri ) <> siralanmis( mt_orj ) ).
  ENDMETHOD.

  "--- Satır kontrolleri; tarife kodu burada normalleştirilir
  METHOD kontrol_et.
    DATA: lv_satir TYPE i,
          lv_var   TYPE abap_bool.

    LOOP AT mt_veri ASSIGNING FIELD-SYMBOL(<v>).
      <v>-tarife = normalize( <v>-tarife ).
    ENDLOOP.

    LOOP AT mt_veri INTO DATA(ls_v).
      lv_satir = sy-tabix.

      IF ls_v-tarife IS INITIAL.
        APPEND VALUE #( satir = lv_satir mesaj = 'Tarife kodu boş (yalnızca harf ve rakam sayılır)' ) TO rt_hata.
      ENDIF.
      IF ls_v-gecerli_bas IS INITIAL.
        APPEND VALUE #( satir = lv_satir mesaj = 'Geçerlilik başlangıcı boş' ) TO rt_hata.
      ENDIF.
      IF ls_v-enerji_bf <= 0.
        APPEND VALUE #( satir = lv_satir mesaj = 'Enerji birim fiyatı sıfırdan büyük olmalı' ) TO rt_hata.
      ENDIF.
      IF ls_v-dagitim_bf < 0 OR ls_v-kademe_lim < 0 OR ls_v-enerji_bf2 < 0.
        APPEND VALUE #( satir = lv_satir mesaj = 'Fiyat ve kademe limiti negatif olamaz' ) TO rt_hata.
      ENDIF.
      IF ls_v-kademe_lim > 0 AND ls_v-enerji_bf2 <= 0.
        APPEND VALUE #( satir = lv_satir mesaj = 'Kademe limiti girildiyse kademe üstü enerji fiyatı da girilmeli' ) TO rt_hata.
      ENDIF.
      IF ls_v-btv_oran < 0 OR ls_v-btv_oran > 100 OR ls_v-kdv_oran < 0 OR ls_v-kdv_oran > 100.
        APPEND VALUE #( satir = lv_satir mesaj = 'BTV ve KDV oranı 0 ile 100 arasında olmalı' ) TO rt_hata.
      ENDIF.

      IF ls_v-tarife IS INITIAL OR ls_v-gecerli_bas IS INITIAL.
        CONTINUE.
      ENDIF.

      " Aynı tarife + tarih iki kez girilmiş mi
      LOOP AT mt_veri TRANSPORTING NO FIELDS
           WHERE tarife = ls_v-tarife AND gecerli_bas = ls_v-gecerli_bas.
        IF sy-tabix < lv_satir.
          APPEND VALUE #( satir = lv_satir
                          mesaj = |{ ls_v-tarife } / { ls_v-gecerli_bas DATE = USER } satır { sy-tabix } ile aynı| ) TO rt_hata.
          EXIT.
        ENDIF.
      ENDLOOP.

      " Yeni anahtar, seçim dışında kaldığı için listede olmayan bir kaydın üzerine yazmasın
      IF NOT line_exists( mt_orj[ tarife = ls_v-tarife gecerli_bas = ls_v-gecerli_bas ] ).
        CLEAR lv_var.
        SELECT SINGLE @abap_true FROM zfd_tarife
          WHERE tarife = @ls_v-tarife AND gecerli_bas = @ls_v-gecerli_bas
          INTO @lv_var.
        IF lv_var = abap_true.
          APPEND VALUE #( satir = lv_satir
                          mesaj = |{ ls_v-tarife } / { ls_v-gecerli_bas DATE = USER } tabloda zaten var (seçim dışında kaldı)| )
                 TO rt_hata.
        ENDIF.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD hata_goster.
    DATA lt_hata TYPE tt_hata.

    lt_hata = it_hata.
    TRY.
        cl_salv_table=>factory( IMPORTING r_salv_table = DATA(lo_p) CHANGING t_table = lt_hata ).
        DATA(lo_cols) = lo_p->get_columns( ).
        lo_cols->set_optimize( abap_true ).
        lo_cols->get_column( 'SATIR' )->set_long_text( 'Satır' ).
        lo_cols->get_column( 'SATIR' )->set_medium_text( 'Satır' ).
        lo_cols->get_column( 'SATIR' )->set_short_text( 'Satır' ).
        lo_cols->get_column( 'MESAJ' )->set_long_text( 'Hata' ).
        lo_cols->get_column( 'MESAJ' )->set_medium_text( 'Hata' ).
        lo_cols->get_column( 'MESAJ' )->set_short_text( 'Hata' ).
        lo_p->get_display_settings( )->set_list_header( CONV #( |Kaydedilmedi: { lines( lt_hata ) } hata| ) ).
        lo_p->set_screen_popup( start_column = 10 end_column = 130 start_line = 3 end_line = 18 ).
        lo_p->display( ).
      CATCH cx_salv_msg cx_salv_not_found.
        MESSAGE |Kaydedilmedi: { lines( lt_hata ) } hata, ilki satır { lt_hata[ 1 ]-satir }| TYPE 'I'.
    ENDTRY.
  ENDMETHOD.

  METHOD kaydet.
    DATA: lt_sil   TYPE tt_tarife,
          lt_yaz   TYPE tt_tarife,
          lv_yeni  TYPE i,
          lv_deg   TYPE i,
          lv_cevap TYPE c LENGTH 1.

    DATA(lt_hata) = kontrol_et( ).
    IF lt_hata IS NOT INITIAL.
      hata_goster( lt_hata ).
      RETURN.
    ENDIF.

    IF degisti( ) = abap_false.
      MESSAGE 'Kaydedilecek değişiklik yok' TYPE 'S'.
      rv = abap_true.
      RETURN.
    ENDIF.

    LOOP AT mt_orj INTO DATA(ls_o).
      IF NOT line_exists( mt_veri[ tarife = ls_o-tarife gecerli_bas = ls_o-gecerli_bas ] ).
        APPEND ls_o TO lt_sil.
      ENDIF.
    ENDLOOP.
    LOOP AT mt_veri INTO DATA(ls_v).
      READ TABLE mt_orj INTO ls_o WITH KEY tarife = ls_v-tarife gecerli_bas = ls_v-gecerli_bas.
      IF sy-subrc <> 0.
        APPEND ls_v TO lt_yaz.
        lv_yeni = lv_yeni + 1.
      ELSEIF ls_o <> ls_v.
        APPEND ls_v TO lt_yaz.
        lv_deg = lv_deg + 1.
      ENDIF.
    ENDLOOP.

    CALL FUNCTION 'POPUP_TO_CONFIRM'
      EXPORTING
        titlebar              = 'Tarife fiyatlarını kaydet'
        text_question         = |{ lv_yeni } yeni, { lv_deg } değişen, { lines( lt_sil ) } silinecek kayıt. Kaydedilsin mi?|
        text_button_1         = 'Kaydet'
        icon_button_1         = 'ICON_SYSTEM_SAVE'
        text_button_2         = 'Vazgeç'
        icon_button_2         = 'ICON_CANCEL'
        default_button        = '1'
        display_cancel_button = abap_false
      IMPORTING
        answer                = lv_cevap
      EXCEPTIONS
        text_not_found        = 1
        OTHERS                = 2.
    IF sy-subrc <> 0 OR lv_cevap <> '1'.
      MESSAGE 'Kaydedilmedi' TYPE 'S'.
      RETURN.
    ENDIF.

    IF lt_sil IS NOT INITIAL.
      DELETE zfd_tarife FROM TABLE @lt_sil.
      IF sy-subrc <> 0.
        ROLLBACK WORK.
        MESSAGE 'Silme başarısız, hiçbir değişiklik kaydedilmedi' TYPE 'S' DISPLAY LIKE 'E'.
        RETURN.
      ENDIF.
    ENDIF.
    IF lt_yaz IS NOT INITIAL.
      MODIFY zfd_tarife FROM TABLE @lt_yaz.
      IF sy-subrc <> 0.
        ROLLBACK WORK.
        MESSAGE 'Yazma başarısız, hiçbir değişiklik kaydedilmedi' TYPE 'S' DISPLAY LIKE 'E'.
        RETURN.
      ENDIF.
    ENDIF.
    COMMIT WORK AND WAIT.

    mt_orj = mt_veri.
    rv = abap_true.
    MESSAGE |Kaydedildi: { lv_yeni } yeni, { lv_deg } değişen, { lines( lt_sil ) } silinen| TYPE 'S'.
  ENDMETHOD.

  "--- abap_true: listeden çık, abap_false: listeye dön
  METHOD cikis_sor.
    DATA lv_cevap TYPE c LENGTH 1.

    CALL FUNCTION 'POPUP_TO_CONFIRM'
      EXPORTING
        titlebar              = 'Kaydedilmemiş değişiklikler'
        text_question         = 'Değişiklikler kaydedilmedi. Kaydedilsin mi?'
        text_button_1         = 'Kaydet'
        icon_button_1         = 'ICON_SYSTEM_SAVE'
        text_button_2         = 'Kaydetmeden çık'
        icon_button_2         = 'ICON_DELETE'
        default_button        = '1'
        display_cancel_button = abap_true
      IMPORTING
        answer                = lv_cevap
      EXCEPTIONS
        text_not_found        = 1
        OTHERS                = 2.
    IF sy-subrc <> 0.
      RETURN.
    ENDIF.

    CASE lv_cevap.
      WHEN '1'.
        rv_cik = kaydet( ).        " kayıt olmazsa (hata / vazgeç) listeye dönülür
      WHEN '2'.
        rv_cik = abap_true.
      WHEN OTHERS.
        rv_cik = abap_false.     " İptal: listeye dön
    ENDCASE.
  ENDMETHOD.

ENDCLASS.

DATA go_bakim TYPE REF TO lcl_bakim.

*----------------------------------------------------------------------*
* ALV geri çağırma (REUSE_ALV_GRID_DISPLAY_LVC yalnızca FORM çağırır)
*----------------------------------------------------------------------*
FORM komut USING iv_ucomm TYPE sy-ucomm
                 cs_sec   TYPE slis_selfield ##CALLED.
  go_bakim->komut( EXPORTING iv_ucomm = iv_ucomm
                   CHANGING  cs_sec   = cs_sec ).
ENDFORM.

*----------------------------------------------------------------------*
* Olaylar
*----------------------------------------------------------------------*
INITIALIZATION.
  gv_t1 = 'Seçim'.

START-OF-SELECTION.
  go_bakim = NEW lcl_bakim( it_tarife = s_tar[]
                            iv_degis  = p_degis ).
  go_bakim->calistir( ).
