/// یک کانفیگ روی موتور، و لینکی که از آن ساخته می‌شود.
///
/// پورت `domain/StudioConfig` و `Services/StudioCombine.renderConfig`. شش
/// جای‌نگهدار الگو همان‌هایی هستند که ورکر هم پر می‌کند: `{{cred}}`،
/// `{{host}}`، `{{port}}`، `{{sni}}`، `{{path}}`، `{{remark}}`. اگر اینجا
/// یکی بیشتر پر شود، لینکی ساخته می‌شود که اشتراک هرگز آن را نمی‌دهد.
library;

class StudioConfigEntry {
  const StudioConfigEntry({
    required this.id,
    required this.userId,
    this.label,
    this.enabled = true,
    this.protocol,
    this.transportType,
    this.credential,
    this.uriTemplate,
    this.routeKey,
    this.exitCc,
  });

  final String id;
  final String userId;
  final String? label;
  final bool enabled;

  /// یک حرف، همان‌گونه که موتور نگه می‌دارد.
  final String? protocol;
  final String? transportType;
  final String? credential;
  final String? uriTemplate;

  /// `null` یعنی ریشه، که کانفیگ نخست هر کس روی آن جواب می‌دهد.
  final String? routeKey;

  /// کشور خروجی، یا `null` برای خروجی خود کلادفلر.
  final String? exitCc;

  static StudioConfigEntry? fromWire(Map<String, Object?> j) {
    final id = (j['id'] ?? '').toString();
    if (id.isEmpty) return null;
    final route = (j['route_key'] ?? '').toString();
    final label = (j['label'] ?? '').toString();
    final cred = (j['credential'] ?? '').toString();
    final template = (j['uri_template'] ?? '').toString();
    final exit = (j['exit_cc'] ?? '').toString();
    return StudioConfigEntry(
      id: id,
      userId: (j['user_id'] ?? '').toString(),
      label: label.isEmpty ? null : label,
      enabled: j['enabled'] != false,
      protocol: (j['protocol'] as String?)?.trim().isEmpty ?? true
          ? null
          : (j['protocol'] as String?),
      transportType: (j['transport_type'] as String?)?.trim().isEmpty ?? true
          ? null
          : (j['transport_type'] as String?),
      credential: cred.isEmpty ? null : cred,
      uriTemplate: template.isEmpty ? null : template,
      routeKey: route.isEmpty ? null : route,
      exitCc: exit.length == 2 ? exit : null,
    );
  }
}
