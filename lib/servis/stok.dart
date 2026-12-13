import '../bicim.dart';
import '../modeller.dart';

/// Stok hareketi türleri.
///  giris: depoya mal girdi
///  ver  : depodan aracıya mal verildi
///  iade : aracı elindeki malı depoya geri getirdi
///  sayim: depoda (araci boş) ya da aracının elinde o an sayılan miktar;
///         önceki hesabın yerine geçer, yalnızca sonraki satışlar düşer
const stokTurleri = ['giris', 'ver', 'iade', 'sayim'];

const stokTurAdi = {
  'giris': 'Depoya giriş',
  'ver': 'Aracıya verildi',
  'iade': 'Aracıdan iade',
  'sayim': 'Sayım',
};

double _d(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int _i(Object? v) => v is num ? v.toInt() : 0;
String _s(Object? v) => v == null ? '' : '$v';

/// satis_firmalar/{fid}/stok/{id}
class StokHareket {
  const StokHareket({
    required this.id,
    required this.tur,
    required this.urun,
    required this.miktar,
    required this.birim,
    this.araci = '',
    required this.tarih,
    this.by = '',
    this.not = '',
  });

  final String id;
  final String tur;
  final String urun;
  final double miktar;
  final String birim;
  final String araci;
  final int tarih;
  final String by;
  final String not;

  factory StokHareket.fromMap(String id, Map<String, dynamic> m) => StokHareket(
        id: id,
        tur: _s(m['tur']),
        urun: _s(m['urun']).trim(),
        miktar: _d(m['miktar']),
        birim: _s(m['birim']).trim(),
        araci: _s(m['araci']).trim(),
        tarih: _i(m['tarih']),
        by: _s(m['by']),
        not: _s(m['not']),
      );

  Map<String, dynamic> toMap() => {
        'tur': tur,
        'urun': urun,
        'miktar': miktar,
        'birim': birim,
        'araci': araci,
        'tarih': tarih,
        'by': by,
        'not': not,
      };
}

/// Ürün adı anahtarı (büyük/küçük harf ve Türkçe harf farkı yok).
String urunAnahtari(String s) => musteriAnahtari(s);

/// Aracı adı anahtarı; boşsa depo (doğrudan satış).
String araciAnahtari(String s) => musteriAnahtari(s);

/// Miktarı toplanabilir birime çevirir: ton → kg; diğerleri olduğu gibi.
(String, double) ortakBirim(String birim, double miktar) {
  final b = birim.trim().toLowerCase();
  if (b == 'ton') return ('kg', miktar * 1000);
  if (b == 'kg' || b == 'kilo' || b == 'kilogram') return ('kg', miktar);
  return (birim.trim(), miktar);
}

/// Bir yerdeki (depo ya da aracı) ürün → birim → miktar.
class StokYer {
  StokYer(this.ad);
  final String ad;
  final Map<String, Map<String, double>> urunler = {};

  /// ürün → birim → son sayım zamanı
  final Map<String, Map<String, int>> sayimlar = {};

  void ekle(String urunKey, String birim, double miktar) {
    final (b, m) = ortakBirim(birim, miktar);
    final u = urunler.putIfAbsent(urunKey, () => {});
    u[b] = ((u[b] ?? 0) + m);
  }

  /// Sayım: miktarı sayılan değere eşitler.
  void ayarla(String urunKey, String birim, double miktar, int zaman) {
    final (b, m) = ortakBirim(birim, miktar);
    urunler.putIfAbsent(urunKey, () => {})[b] = m;
    sayimlar.putIfAbsent(urunKey, () => {})[b] = zaman;
  }

  /// Toplam kilogram (kg/ton birimli ürünler).
  double get kg => urunler.values.fold(0.0, (a, u) => a + (u['kg'] ?? 0));

  /// kg dışındaki birimlerin toplamı (ör. {'çuval': 4}).
  Map<String, double> get digerBirimler {
    final r = <String, double>{};
    for (final u in urunler.values) {
      for (final e in u.entries) {
        if (e.key == 'kg') continue;
        r[e.key] = (r[e.key] ?? 0) + e.value;
      }
    }
    r.removeWhere((_, v) => v.abs() < 0.0005);
    return r;
  }

  bool get bos => urunler.values
      .every((u) => u.values.every((v) => v.abs() < 0.0005));

  bool get eksiVar =>
      urunler.values.any((u) => u.values.any((v) => v < -0.0005));

  /// "1.250 kg", "300 kg + 4 çuval" gibi kısa yazım.
  String get yazi => stokYazisi(kg, digerBirimler);
}

String stokYazisi(double kg, Map<String, double> diger) {
  final p = <String>[
    if (kg.abs() >= 0.0005 || diger.isEmpty) '${sayi(_yuvarla(kg))} kg',
    for (final e in diger.entries) '${sayi(_yuvarla(e.value))} ${e.key}',
  ];
  return p.join(' + ');
}

double _yuvarla(double v) => (v * 1000).round() / 1000;

/// Depo ve aracıların elindeki satılmamış mal.
///
/// - Giriş depoya ekler; aracıya verilen depodan düşer, aracının eline geçer;
///   iade aracıdan düşer, depoya döner.
/// - Sayım, o yerdeki (depo ya da aracı) miktarı sayılan değere eşitler;
///   sayımdan önceki satışlar artık etkilemez, sonrakiler düşer.
/// - Satışlar, o ürünün ilk stok kaydından itibaren sayılır: ilk kayıt giriş
///   ise o günün başından, sayım ise sayım anından (daha eski satışlar stoğu
///   etkilemez). Aracılı satış aracının elinden, aracısız (doğrudan) satış
///   depodan düşer. Kendisine hiç mal verilmemiş (ya da elinde sayım
///   yapılmamış) aracının satışı da depodan düşer.
/// - Stoğa hiç girmemiş ürünlerin satışları sayılmaz.
class StokDurumu {
  StokDurumu._();

  final StokYer depo = StokYer('Depo');

  /// aracı anahtarı → aracının eli
  final Map<String, StokYer> aracilar = {};

  /// ürün anahtarı → görünen ad
  final Map<String, String> urunAdlari = {};

  /// ürün anahtarı → satışların sayılmaya başladığı an
  final Map<String, int> baslangic = {};

  StokYer araciEli(String ad) =>
      aracilar.putIfAbsent(araciAnahtari(ad), () => StokYer(ad.trim()));

  StokYer _yer(String araci) =>
      araci.trim().isEmpty ? depo : araciEli(araci);

  /// [baslangicDisaridan]: saha çalışanında hareketler okunamadığı için
  /// başlangıç günleri yöneticinin yazdığı özetten gelir.
  factory StokDurumu.hesapla(
    Iterable<StokHareket> hareketler,
    Iterable<Siparis> siparisler, {
    Map<String, int>? baslangicDisaridan,
  }) {
    final s = StokDurumu._();
    final l = hareketler
        .where((h) =>
            urunAnahtari(h.urun).isNotEmpty &&
            (h.tur == 'sayim' ? h.miktar.isFinite : h.miktar > 0))
        .toList()
      ..sort((a, b) => a.tarih.compareTo(b.tarih));

    if (baslangicDisaridan != null) {
      s.baslangic.addAll(baslangicDisaridan);
    } else {
      for (final h in l) {
        final k = urunAnahtari(h.urun);
        if (s.baslangic.containsKey(k)) continue;
        final t = DateTime.fromMillisecondsSinceEpoch(h.tarih);
        s.baslangic[k] = h.tur == 'sayim'
            ? h.tarih
            : DateTime(t.year, t.month, t.day).millisecondsSinceEpoch;
      }
    }

    // Mal verilmiş ya da elinde sayım yapılmış aracılar.
    final malAlan = {
      for (final h in l)
        if (h.araci.trim().isNotEmpty) araciAnahtari(h.araci)
    };

    // Hareketler ve satışlar zaman sırasıyla işlenir (sayım öncesini siler).
    final olaylar = <(int, int, Object)>[
      for (final h in l) (h.tarih, 0, h),
      for (final sp in siparisler)
        if (sp.miktar > 0) (sp.olusturma, 1, sp),
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));

    for (final (_, _, o) in olaylar) {
      if (o is StokHareket) {
        final k = urunAnahtari(o.urun);
        s.urunAdlari.putIfAbsent(k, () => o.urun);
        switch (o.tur) {
          case 'giris':
            s.depo.ekle(k, o.birim, o.miktar);
          case 'ver':
            s.depo.ekle(k, o.birim, -o.miktar);
            s.araciEli(o.araci).ekle(k, o.birim, o.miktar);
          case 'iade':
            s.depo.ekle(k, o.birim, o.miktar);
            s.araciEli(o.araci).ekle(k, o.birim, -o.miktar);
          case 'sayim':
            s._yer(o.araci).ayarla(k, o.birim, o.miktar, o.tarih);
        }
      } else if (o is Siparis) {
        final k = urunAnahtari(o.urun);
        final bas = s.baslangic[k];
        if (bas == null || o.olusturma < bas) continue;
        s.urunAdlari.putIfAbsent(k, () => o.urun.trim());
        final a = araciAnahtari(o.araci);
        final yer = a.isNotEmpty && malAlan.contains(a) ? s.araciEli(o.araci) : s.depo;
        yer.ekle(k, o.birim, -o.miktar);
      }
    }
    return s;
  }

  /// Aracının elindeki mal; stokla ilgisi yoksa null.
  StokYer? elinde(String araciAdi) => aracilar[araciAnahtari(araciAdi)];

  /// Saha çalışanları için yöneticinin firma kaydına yazdığı özet:
  /// her aracıya net verilen (verilen − iade; sayım varsa sayım + sonrası),
  /// son sayım anı ve ürünlerin başlangıç günü.
  /// Saha çalışanı kendi satışlarını bunun üstüne düşerek "Elinde"yi bulur.
  static Map<String, dynamic> sahaOzeti(Iterable<StokHareket> hareketler) {
    final s = StokDurumu.hesapla(hareketler, const []);
    final aracilar = <Map<String, dynamic>>[];
    for (final a in s.aracilar.values) {
      final urunler = <Map<String, dynamic>>[];
      for (final u in a.urunler.entries) {
        for (final b in u.value.entries) {
          final sayim = a.sayimlar[u.key]?[b.key];
          urunler.add({
            'urun': s.urunAdlari[u.key] ?? u.key,
            'birim': b.key,
            'net': _yuvarla(b.value),
            if (sayim != null) 'sayim': sayim,
          });
        }
      }
      aracilar.add({'ad': a.ad, 'urunler': urunler});
    }
    aracilar.sort((a, b) => '${a['ad']}'.compareTo('${b['ad']}'));
    final bas = [
      for (final e in s.baslangic.entries)
        {'urun': s.urunAdlari[e.key] ?? e.key, 'bas': e.value}
    ]..sort((a, b) => '${a['urun']}'.compareTo('${b['urun']}'));
    final imza = [
      for (final a in aracilar)
        '${a['ad']}=${(a['urunler'] as List).map((u) => '${u['urun']}:${u['birim']}:${u['net']}:${u['sayim'] ?? ''}').join(',')}',
      for (final b in bas) '${b['urun']}@${b['bas']}',
    ].join('|');
    return {'aracilar': aracilar, 'baslangic': bas, 'imza': imza};
  }

  /// Saha çalışanının kendi elindeki mal: özetteki net verilen eksi
  /// görebildiği satışlar (aracı adı kendisine ait olanlar).
  /// [adlar]: çalışanın aracı olarak geçtiği adlar.
  static StokYer? sahaElinde(
      Map? ozet, Iterable<String> adlar, Iterable<Siparis> siparisler) {
    if (ozet == null) return null;
    final anahtarlar = {for (final a in adlar) araciAnahtari(a)}
      ..removeWhere((e) => e.isEmpty);
    final bas = <String, int>{
      for (final b in (ozet['baslangic'] as List? ?? const []).whereType<Map>())
        urunAnahtari(_s(b['urun'])): _i(b['bas'])
    };
    final hareketler = <StokHareket>[];
    var bulundu = false;
    for (final a in (ozet['aracilar'] as List? ?? const []).whereType<Map>()) {
      final ad = _s(a['ad']);
      if (!anahtarlar.contains(araciAnahtari(ad))) continue;
      bulundu = true;
      for (final u in (a['urunler'] as List? ?? const []).whereType<Map>()) {
        final net = _d(u['net']);
        final sayim = u['sayim'];
        if (sayim is num) {
          // Sayımdaki miktar (+ sonrasında verilen/iade) o anda eldeydi;
          // yalnızca sayımdan sonraki satışlar düşer.
          hareketler.add(StokHareket(
              id: '',
              tur: 'sayim',
              urun: _s(u['urun']),
              miktar: net,
              birim: _s(u['birim']),
              araci: ad,
              tarih: sayim.toInt()));
          continue;
        }
        if (net == 0) continue;
        hareketler.add(StokHareket(
            id: '',
            tur: net > 0 ? 'ver' : 'iade',
            urun: _s(u['urun']),
            miktar: net.abs(),
            birim: _s(u['birim']),
            araci: ad,
            tarih: 0));
      }
    }
    if (!bulundu) return null;
    if (hareketler.isEmpty) return StokYer('Elinde');
    final benim = siparisler
        .where((s) => anahtarlar.contains(araciAnahtari(s.araci)));
    final s = StokDurumu.hesapla(hareketler, benim, baslangicDisaridan: bas);
    final r = StokYer('Elinde');
    for (final a in s.aracilar.values) {
      for (final u in a.urunler.entries) {
        for (final b in u.value.entries) {
          r.ekle(u.key, b.key, b.value);
        }
      }
    }
    return r;
  }
}
