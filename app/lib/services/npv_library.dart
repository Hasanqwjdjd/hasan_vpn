import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'link_parser.dart';

/// NPV — کتابخانهٔ لینک‌های کاربر (پورت `engines/npv/NpvLibrary.kt`).
///
/// هر ورودی یک لینک استاندارد است و روی هستهٔ Xray اجرا می‌شود. فایل بومی
/// `.npvt`/`.npvs` پورت نشده است: Hasan فایل‌گزین و برنامهٔ NPV Tunnel ندارد.
class NpvEntry {
  const NpvEntry({
    required this.id,
    required this.name,
    required this.uri,
    this.source = 'mine',
    this.addedAt = 0,
  });

  /// همان شناسهٔ سرور در [LinkParser.stableId] تا با لیست V2Ray یکی شود.
  final String id;
  final String name;
  final String uri;

  /// «mine» برای ورودی خود کاربر؛ شناسهٔ منبع برای ورودی لیست‌ها.
  final String source;
  final int addedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'uri': uri,
        'source': source,
        'addedAt': addedAt,
      };

  /// یک ورودی آسیب‌دیده رد می‌شود، نه کل کتابخانه.
  static NpvEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final uri = raw['uri']?.toString() ?? '';
    if (id.isEmpty || uri.isEmpty) return null;
    return NpvEntry(
      id: id,
      name: (raw['name']?.toString().trim().isNotEmpty ?? false)
          ? raw['name'].toString().trim()
          : uri,
      uri: uri,
      source: raw['source']?.toString().isNotEmpty == true
          ? raw['source'].toString()
          : 'mine',
      addedAt: (raw['addedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class NpvLibrary {
  NpvLibrary._();

  static const String storageKey = 'npv_library_v1';

  /// پروتکل‌هایی که هستهٔ Xray حسن می‌خواند (لیست MLM: socks و tuic را ندارد).
  static const List<String> runnableSchemes = <String>[
    'vless',
    'vmess',
    'trojan',
    'ss',
    'hysteria2',
    'hy2',
  ];

  /// لینکی که هسته می‌تواند به نشانی تبدیل کند.
  static bool isRunnableUri(String uri) {
    final link = uri.trim();
    final lower = link.toLowerCase();
    if (!runnableSchemes.any((scheme) => lower.startsWith('$scheme://'))) {
      return false;
    }
    final server = LinkParser.parse(link, id: 'npv_probe');
    if (server == null || server.port <= 0 || server.port > 65535) return false;
    // vmess و ss می‌توانند کل نشانی را base64 داشته باشند و Uri میزبان نبیند.
    final scheme = lower.split('://').first;
    if (scheme == 'vmess' || scheme == 'ss') return true;
    final parsed = Uri.tryParse(link);
    return parsed != null && parsed.host.trim().isNotEmpty;
  }

  /// لینک‌های استاندارد داخل یک متن، بی‌تکرار و به همان ترتیب.
  static List<String> extractLinks(String text) {
    final out = <String>[];
    for (final link in LinkParser.extractLinks(text)) {
      if (!isRunnableUri(link)) continue;
      if (!out.contains(link)) out.add(link);
    }
    return out;
  }

  static String idOf(String uri) => LinkParser.stableId('c', uri.trim());

  /// نام از بخش `#` لینک؛ اگر نبود، از نشانی سرور.
  static String nameOf(String uri) {
    final link = uri.trim();
    final hash = link.indexOf('#');
    if (hash >= 0 && hash + 1 < link.length) {
      try {
        final decoded = Uri.decodeComponent(link.substring(hash + 1)).trim();
        if (decoded.isNotEmpty) return decoded;
      } catch (_) {}
    }
    final server = LinkParser.parse(link, id: idOf(link));
    final name = server?.displayName.trim() ?? '';
    if (name.isNotEmpty) return name;
    return link.length > 28 ? '${link.substring(0, 28)}…' : link;
  }

  /// ورودی‌های تازه از یک متن؛ تکرار با [known] و داخل خود متن حذف می‌شود.
  static List<NpvEntry> entriesFrom(
    String text, {
    String source = 'mine',
    int? now,
    Iterable<String> known = const <String>[],
  }) {
    final stamp = now ?? DateTime.now().millisecondsSinceEpoch;
    final seen = <String>{...known};
    final out = <NpvEntry>[];
    for (final link in extractLinks(text)) {
      final id = idOf(link);
      if (!seen.add(id)) continue;
      out.add(NpvEntry(
        id: id,
        name: nameOf(link),
        uri: link,
        source: source,
        addedAt: stamp,
      ));
    }
    return out;
  }

  /// افزودن [incoming] به [current]؛ ورودی تکراری وارد نمی‌شود.
  static List<NpvEntry> merge(
    List<NpvEntry> current,
    List<NpvEntry> incoming,
  ) {
    final seen = current.map((e) => e.id).toSet();
    return <NpvEntry>[
      ...current,
      ...incoming.where((e) => seen.add(e.id)),
    ];
  }

  /// سریع‌ترین اول: اندازه‌گیری‌شده‌ها به ترتیب تاخیر، بعد اندازه‌گیری‌نشده‌ها
  /// (تازه‌ترین اول)، بعد آن‌هایی که جواب ندادند.
  static List<NpvEntry> rank(
    List<NpvEntry> list, {
    Map<String, int> live = const <String, int>{},
  }) {
    int pingOf(NpvEntry e) => live[e.id] ?? 0;
    final out = List<NpvEntry>.from(list);
    out.sort((a, b) {
      final pa = pingOf(a);
      final pb = pingOf(b);
      int group(int p) => p > 0 ? 0 : (p == 0 ? 1 : 2);
      final g = group(pa).compareTo(group(pb));
      if (g != 0) return g;
      if (pa > 0 && pb > 0) return pa.compareTo(pb);
      return b.addedAt.compareTo(a.addedAt);
    });
    return out;
  }

  static List<NpvEntry> decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <NpvEntry>[];
    try {
      final data = jsonDecode(raw);
      if (data is! List) return <NpvEntry>[];
      final out = <NpvEntry>[];
      for (final item in data) {
        final entry = NpvEntry.fromJson(item);
        if (entry != null) out.add(entry);
      }
      return out;
    } catch (_) {
      return <NpvEntry>[];
    }
  }

  static String encode(List<NpvEntry> entries) =>
      jsonEncode(entries.map((e) => e.toJson()).toList());

  static Future<List<NpvEntry>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return decode(prefs.getString(storageKey));
  }

  static Future<void> save(List<NpvEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, encode(entries));
  }
}
