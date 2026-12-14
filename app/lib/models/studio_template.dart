/// یک قالب کانفیگ: شکلی که یک کانفیگ از آن ساخته می‌شود.
library;

class StudioTemplate {
  const StudioTemplate({
    required this.id,
    this.name = '',
    this.protocol,
    this.transportType,
    this.fingerprint,
    this.alpn = const <String>[],
    this.ownPath,
    this.nodeIds = const <String>[],
    this.isDefault = false,
    this.archived = false,
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final String? protocol;
  final String? transportType;
  final String? fingerprint;
  final List<String> alpn;
  final bool? ownPath;
  final List<String> nodeIds;
  final bool isDefault;
  final bool archived;
  final int createdAt;
  final int updatedAt;

  static StudioTemplate? fromWire(Map<String, Object?> j) {
    final id = (j['id'] ?? '').toString();
    if (id.isEmpty) return null;
    final security = (j['security'] is Map)
        ? (j['security'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final advanced = (j['advanced'] is Map)
        ? (j['advanced'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final nodes = (j['nodes'] as List?) ?? const [];
    final alpn = (security['alpn'] as List?) ?? const [];
    return StudioTemplate(
      id: id,
      name: (j['name'] ?? '').toString(),
      protocol: (j['protocol'] as String?)?.trim().isEmpty ?? true
          ? null
          : (j['protocol'] as String?),
      transportType: (j['transport_type'] as String?)?.trim().isEmpty ?? true
          ? null
          : (j['transport_type'] as String?),
      fingerprint: (security['fingerprint'] as String?)?.trim().isEmpty ?? true
          ? null
          : (security['fingerprint'] as String?),
      alpn: <String>[for (final e in alpn) e.toString()],
      ownPath: advanced['own_path'] is bool ? advanced['own_path'] as bool : null,
      nodeIds: <String>[for (final e in nodes) e.toString()],
      isDefault: j['is_default'] == true,
      archived: j['archived'] == true,
      createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
      updatedAt: (j['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, Object?> toBody() => <String, Object?>{
        'name': name,
        'protocol': protocol,
        'transport_type': transportType,
        'security': <String, Object?>{
          'fingerprint': fingerprint,
          'alpn': alpn,
        },
        'advanced': <String, Object?>{'own_path': ownPath},
        'nodes': nodeIds,
        'is_default': isDefault,
      };
}
