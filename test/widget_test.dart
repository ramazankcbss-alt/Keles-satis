import 'package:flutter_test/flutter_test.dart';
import 'package:keles_satis/bicim.dart';
import 'package:keles_satis/ekranlar/arama.dart';
import 'package:keles_satis/ekranlar/formlar.dart';
import 'package:keles_satis/modeller.dart';
import 'package:keles_satis/servis/benzer.dart';
import 'package:keles_satis/servis/bildirim.dart';
import 'package:keles_satis/servis/stok.dart';

Siparis _s({double? fiyat, bool teslim = false, List<double> odemeler = const []}) =>
    Siparis(
      id: '1',
      no: 1,
      musteri: 'Ahmet',
      urun: 'Domates',
      miktar: 100,
      birim: 'kg',
      olusturan: 'u',
      olusturma: 1,
      fiyat: fiyat,
      teslim: teslim,
      tahsilatlar: [
        for (final o in odemeler) Tahsilat(tutar: o, yontem: 'Nakit', tarih: 1, by: 'u')
      ],
    );

void main() {
  test('Benzer müşteri adları önerilir, farklı kişiler önerilmez', () {
    final g = benzerGruplar([
      'Mesut Yakut',
      'mesut  yakut',
      'Mesut Yakt',
      'Derya Abla',
      'Derya Abla Kaynanası',
      'Ekrem Komşu',
      'Meryem Komşu',
    ], {});
    expect(g.length, 1);
    expect(g.first.toSet(), {'Mesut Yakut', 'mesut  yakut', 'Mesut Yakt'});
    // "Aynı değil" denen çift bir daha önerilmez.
    expect(
        benzerGruplar(['Mesut Yakut', 'Mesut Yakt'],
            {ciftAnahtari('Mesut Yakut', 'Mesut Yakt')}),
        isEmpty);
  });

  test('Ürün bazında satış ve alacak toplanır', () {
    final l = [
      _s(fiyat: 10, teslim: true, odemeler: [400]),
      _s(fiyat: 10, teslim: true),
    ];
    final u = urunOzetleri(l);
    expect(u.length, 1);
    expect(u.first.ad, 'Domates');
    expect(u.first.miktar['kg'], 200);
    expect(u.first.tutar, 2000);
    expect(u.first.odenen, 400);
    expect(u.first.kalan, 1600);
  });

  test('Aracı sıralaması kilo ve sipariş sayısına göre hesaplanır', () {
    Siparis s(String araci, double miktar, String birim, int t) => Siparis(
        id: '$araci$t',
        no: t,
        musteri: 'M',
        urun: 'Çekirdek',
        miktar: miktar,
        birim: birim,
        araci: araci,
        olusturan: 'u',
        olusturma: t);
    final simdi = DateTime(2026, 11, 10);
    final buAy = DateTime(2026, 11, 2).millisecondsSinceEpoch;
    final gecenAy = DateTime(2026, 10, 2).millisecondsSinceEpoch;
    final o = AraciOzeti.hesapla([
      s('Ali', 35, 'kg', buAy),
      s('ali', 1, 'ton', gecenAy),
      s('Veli', 200, 'kg', buAy),
      s('', 10, 'adet', buAy),
    ], simdi);
    expect(o.ay, '2026-11');
    expect(o.tum.first.ad, 'Ali');
    expect(o.tum.first.kg, 1035);
    expect(o.tum.first.siparis, 2);
    expect(o.buAy.first.ad, 'Veli');
    expect(o.buAy.map((x) => x.ad), contains(dogrudanSatis));
    expect(AraciOzeti.hesapla([s('Ali', 35, 'kg', buAy)], simdi).imza,
        AraciOzeti.hesapla([s('Ali', 35, 'kg', buAy)], simdi).imza);
  });

  test('Aynı müşteri farklı yazılsa da tek kişi sayılır', () {
    expect(musteriAnahtari('Mesut  YAKUT '), musteriAnahtari('mesut yakut'));
    expect(musteriAnahtari('İbrahim Işık'), musteriAnahtari('ibrahim ışık'));
    expect(musteriAnahtari('Ekrem Komşu') == musteriAnahtari('Meryem Komşu'),
        false);
  });

  test('Aşamalar sırayla ilerler', () {
    expect(_s().asama, Asama.fiyat);
    expect(_s(fiyat: 12.5).asama, Asama.teslim);
    expect(_s(fiyat: 12.5, teslim: true).asama, Asama.tahsilat);
    expect(_s(fiyat: 12.5, teslim: true, odemeler: [1250]).asama, Asama.tamam);
  });

  test('Kısmi tahsilat ve kalan', () {
    final s = _s(fiyat: 12.5, teslim: true, odemeler: [500, 250.25]);
    expect(s.toplam, 1250);
    expect(s.odenen, 750.25);
    expect(s.kalan, 499.75);
    expect(s.asama, Asama.tahsilat);
  });

  test('Fazla ödeme kalanı eksiye düşürmez', () {
    final s = _s(fiyat: 10, teslim: true, odemeler: [1500]);
    expect(s.kalan, 0);
    expect(s.asama, Asama.tamam);
  });

  test('Sayı okuma (Türkçe yazım)', () {
    expect(sayiOku('1.234,5'), 1234.5);
    expect(sayiOku('12,75'), 12.75);
    expect(sayiOku('15.5'), 15.5);
    expect(sayiOku('3.125'), 3125);
    expect(sayiOku('1.250.000'), 1250000);
    expect(sayiOku('2.50'), 2.5);
    expect(sayiOku(' 2 500 '), 2500);
    expect(sayiOku(''), isNull);
    expect(sayiOku('abc'), isNull);
  });

  test('Firma ürün bulma büyük/küçük harf duyarsız', () {
    const f = Firma(
      id: 'f',
      ad: 'KELEŞ TARIM',
      altyazi: '',
      sahip: 'u',
      uyeler: ['u'],
      yoneticiler: ['u'],
      birimler: [],
      urunler: [Urun(ad: 'Domates', birim: 'kasa', fiyat: 150, em: '🍅')],
      kod: 'X',
      sayac: 0,
    );
    expect(f.urunBul(' domates ')?.birim, 'kasa');
    expect(f.birimListesi, varsayilanBirimler);
    expect(f.yonetici('u'), isTrue);
  });

  test('Toplam yazılınca birim fiyat hesaplanır', () {
    final h = FiyatHesap();
    h.miktar.text = '250';
    h.miktarDegisti();
    h.toplam.text = '3.125';
    h.toplamDegisti();
    expect(h.fiyat.text, '12,5');
    expect(h.kaydedilecekFiyat, 12.5);

    // Miktar değişince, son yazılan toplam sabit kalır, fiyat yeniden hesaplanır.
    h.miktar.text = '500';
    h.miktarDegisti();
    expect(h.fiyat.text, '6,25');

    // Bölünmeyen tutarda kaydedilen fiyat toplamı birebir tutturur.
    h.miktar.text = '3';
    h.toplam.text = '1000';
    h.toplamDegisti();
    expect(h.fiyat.text, '333,3333');
    expect((h.kaydedilecekFiyat! * 3).toStringAsFixed(2), '1000.00');
  });

  test('Fiyat yazılınca toplam hesaplanır', () {
    final h = FiyatHesap(miktar: 120, fiyat: null);
    h.fiyat.text = '17,75';
    h.fiyatDegisti();
    expect(h.toplam.text, '2130');
    expect(h.toplamGirildi, isFalse);
    h.toplam.text = '';
    h.toplamDegisti();
    expect(h.fiyat.text, '');
    expect(h.bos, isTrue);
  });

  test('Son işlem okunur ve bildirim metni oluşur', () {
    final s = Siparis.fromMap('x', {
      'no': 7,
      'musteri': 'Ahmet',
      'urun': 'Çekirdek',
      'miktar': 250,
      'birim': 'kg',
      'olusturan': 'a',
      'olusturma': 1,
      'fiyat': 10,
      'teslim': true,
      'tahsilatlar': [
        {'tutar': 1000, 'yontem': 'Nakit', 'tarih': 2, 'by': 'b'}
      ],
      'sonIslem': {'tur': 'tahsilat', 'by': 'b', 'tarih': 5, 'tutar': 1000, 'yontem': 'Nakit'},
    });
    expect(s.sonIslemTur, 'tahsilat');
    expect(s.sonIslemBy, 'b');
    expect(s.sonIslemTarih, 5);
    final (baslik, metin) = Hareketler.metinOlustur(s, 'Mehmet');
    expect(baslik, contains('Tahsilat #7'));
    expect(metin, contains('Mehmet'));
    expect(metin, contains('Nakit'));
    expect(metin, contains('Kalan'));
  });

  test('Aracı okunur; boşsa doğrudan satış sayılır', () {
    final a = Siparis.fromMap('1', {'musteri': 'A', 'urun': 'Çekirdek', 'miktar': 1, 'araci': ' Mehmet '});
    final b = Siparis.fromMap('2', {'musteri': 'B', 'urun': 'Çekirdek', 'miktar': 1});
    expect(a.araci, 'Mehmet');
    expect(a.araciAdi, 'Mehmet');
    expect(b.araciAdi, dogrudanSatis);
  });

  test('Arama Türkçe harf farklarını önemsemez, sipariş no ile bulur', () {
    expect(araMetni('Ilıcalı Şükrü ÇİFTÇİ'), 'ilicali sukru ciftci');
    final s = Siparis.fromMap('1', {
      'no': 42,
      'musteri': 'Şükrü Ilıcalı',
      'urun': 'Çekirdek',
      'miktar': 10,
      'araci': 'Mehmet Öz',
    });
    expect(aramadaEslesir(s, 'sukru'), isTrue);
    expect(aramadaEslesir(s, 'ILICALI'), isTrue);
    expect(aramadaEslesir(s, 'cekirdek'), isTrue);
    expect(aramadaEslesir(s, 'mehmet oz'), isTrue);
    expect(aramadaEslesir(s, '#42'), isTrue);
    expect(aramadaEslesir(s, '42'), isTrue);
    expect(aramadaEslesir(s, 'ahmet'), isFalse);
  });

  test('Saha bağlantıları okunur', () {
    final s = Siparis.fromMap('1', {
      'musteri': 'A', 'urun': 'Çekirdek', 'miktar': 1,
      'araci': 'Halime', 'gorenler': ['h1'],
    });
    expect(s.gorenler, ['h1']);
    final f = Firma.fromMap('f', {
      'ad': 'X', 'sahip': 'u', 'uyeler': ['u'], 'yoneticiler': ['u'],
      'saha': ['h1'], 'sahaAraci': {'h1': ['Halime', 'Halime Hanım']},
    });
    expect(f.saha, ['h1']);
    expect(f.sahaAraci['h1'], ['Halime', 'Halime Hanım']);
    expect(araMetni('Halime Hanım'), araMetni('HALİME HANIM'));
  });

  group('Stok', () {
    final gun1 = DateTime(2026, 12, 1, 9).millisecondsSinceEpoch;
    final gun2 = DateTime(2026, 12, 2, 9).millisecondsSinceEpoch;
    StokHareket h(String tur, double m, {String araci = '', String birim = 'kg', int? t}) =>
        StokHareket(id: '', tur: tur, urun: 'Domates', miktar: m, birim: birim, araci: araci, tarih: t ?? gun1);
    Siparis sp(double m, {String araci = '', int? t, String birim = 'kg', String urun = 'domates'}) => Siparis(
        id: '$m$araci', no: 1, musteri: 'M', urun: urun, miktar: m, birim: birim,
        araci: araci, olusturan: 'u', olusturma: t ?? gun2);

    test('Giriş, aracıya verme, iade ve satışlar doğru düşer', () {
      final s = StokDurumu.hesapla([
        h('giris', 2, birim: 'ton'),
        h('ver', 500, araci: 'Ali Veli'),
        h('iade', 100, araci: 'ali  VELİ'),
      ], [
        sp(150, araci: 'Ali Veli'), // Ali'nin elinden
        sp(300), // doğrudan: depodan
        sp(50, araci: 'Hasan'), // Hasan'a mal verilmedi: depodan
        sp(999, t: gun1 - 86400000), // ilk girişten önce: sayılmaz
        sp(10, urun: 'Biber'), // stokta olmayan ürün: sayılmaz
      ]);
      expect(s.depo.kg, 2000 - 500 + 100 - 300 - 50);
      expect(s.elinde('ali veli')!.kg, 500 - 100 - 150);
      expect(s.elinde('Ali Veli')!.yazi, '250 kg');
      expect(s.elinde('Hasan'), isNull);
    });

    test('İlk giriş günündeki satış (girişten önceki saatte) sayılır', () {
      final sabah = DateTime(2026, 12, 1, 7).millisecondsSinceEpoch;
      final s = StokDurumu.hesapla([h('giris', 100)], [sp(10, t: sabah)]);
      expect(s.depo.kg, 90);
    });

    test('Saha çalışanı özetten kendi elindekini hesaplar', () {
      final hareketler = [h('giris', 1000), h('ver', 400, araci: 'Ali Veli'), h('ver', 200, araci: 'Hasan')];
      final ozet = StokDurumu.sahaOzeti(hareketler);
      final e = StokDurumu.sahaElinde(ozet, ['ALİ VELİ'], [
        sp(120, araci: 'Ali Veli'),
        sp(30), // aracısız: Ali'nin elinden düşmez
      ]);
      expect(e!.kg, 280);
      expect(StokDurumu.sahaElinde(ozet, ['Mehmet'], const []), isNull);
      // Özet aynı kaldıkça imza değişmez (gereksiz yazma olmaz).
      expect(StokDurumu.sahaOzeti(hareketler)['imza'], ozet['imza']);
    });

    final ogle = DateTime(2026, 12, 2, 12).millisecondsSinceEpoch;
    final sabah2 = DateTime(2026, 12, 2, 8).millisecondsSinceEpoch;
    final aksam2 = DateTime(2026, 12, 2, 18).millisecondsSinceEpoch;

    test('Depo sayımı önceki hesabın yerine geçer, sonraki satışlar düşer', () {
      final s = StokDurumu.hesapla([
        h('giris', 1000),
        h('sayim', 900, t: ogle),
      ], [
        sp(200, t: sabah2), // sayımdan önce: sayım bunu zaten içeriyor
        sp(100, t: aksam2),
      ]);
      expect(s.depo.kg, 800);
    });

    test('İlk kayıt sayımsa sayımdan önceki satışlar sayılmaz', () {
      final s = StokDurumu.hesapla([h('sayim', 0.5, birim: 'ton', t: ogle)],
          [sp(70, t: sabah2), sp(50, t: aksam2)]);
      expect(s.depo.kg, 450);
    });

    test('Aracı sayımı depodan düşmez; saha da aynı sonucu bulur', () {
      final hareketler = [h('giris', 1000), h('sayim', 300, araci: 'Ali Veli', t: ogle)];
      final satislar = [sp(40, araci: 'Ali Veli', t: sabah2), sp(100, araci: 'Ali Veli', t: aksam2)];
      final s = StokDurumu.hesapla(hareketler, satislar);
      expect(s.depo.kg, 1000);
      expect(s.elinde('Ali Veli')!.kg, 200);
      final e = StokDurumu.sahaElinde(
          StokDurumu.sahaOzeti(hareketler), ['Ali Veli'], satislar);
      expect(e!.kg, 200);
    });
  });

  test('Sipariş silme: ekip her siparişi, saha yalnızca kendi tahsilatsızını', () {
    final bos = _s();
    final odenmis = _s(fiyat: 10, teslim: true, odemeler: [100]);
    expect(siparisSilmeYetkisi(uye: true, saha: false, uid: 'x', s: odenmis), isTrue);
    expect(siparisSilmeYetkisi(uye: false, saha: true, uid: 'u', s: bos), isTrue);
    expect(siparisSilmeYetkisi(uye: false, saha: true, uid: 'u', s: odenmis), isFalse);
    expect(siparisSilmeYetkisi(uye: false, saha: true, uid: 'baska', s: bos), isFalse);
  });
}
