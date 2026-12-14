/// یک بسته: یک دسته شرایط که به چند نفر داده می‌شود.
///
/// هیچ پولی در آن نیست. شرایط کاربر از روی بسته کپی می‌شود، نه ارجاع.
library;

enum StudioExpiryMode { absolute, onFirstConnect }

extension StudioExpiryModeWire on StudioExpiryMode {
  String get wire => this == StudioExpiryMode.onFirstConnect
      ? 'on_first_connect'
      : 'absolute';
  static StudioExpiryMode from(String? s) =>
      s == 'on_first_connect' ? StudioExpiryMode.onFirstConnect : StudioExpiryMode.absolute;
}

enum StudioResetPolicy { none, daily, weekly, monthly }

extension StudioResetPolicyWire on StudioResetPolicy {
  String get wire => name.toLowerCase();
  static StudioResetPolicy from(String? s) {
    switch (s?.toLowerCase()) {
      case 'daily':
        return StudioResetPolicy.daily;
      case 'weekly':
        return StudioResetPolicy.weekly;
      case 'monthly':
        return StudioResetPolicy.monthly;
      default:
        return StudioResetPolicy.none;
    }
  }
}

class StudioPlan {
  const StudioPlan({
    required this.id,
    this.name = '',
    this.quotaBytes,
    this.durationDays,
    this.expiryMode = StudioExpiryMode.absolute,
    this.dailyQuotaBytes,
    this.reset = StudioResetPolicy.none,
    this.deviceLimit,
    this.connLimit,
    this.ipLimit,
    this.templateId,
    this.isDefault = false,
    this.archived = false,
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String name;
  final int? quotaBytes;
  final int? durationDays;
  final StudioExpiryMode expiryMode;
  final int? dailyQuotaBytes;
  final StudioResetPolicy reset;
  final int? deviceLimit;
  final int? connLimit;
  final int? ipLimit;
  final String? templateId;
  final bool isDefault;
  final bool archived;
  final int createdAt;
  final int updatedAt;

  bool get isUnlimitedVolume => quotaBytes == null || quotaBytes! <= 0;
  bool get isOpenEnded => durationDays == null || durationDays! <= 0;

  static StudioPlan? fromWire(Map<String, Object?> j) {
    final id = (j['id'] ?? '').toString();
    if (id.isEmpty) return null;
    final policy = (j['policy'] is Map)
        ? (j['policy'] as Map).cast<String, Object?>()
        : j;
    int? positive(Object? v) {
      final n = (v is num) ? v.toInt() : int.tryParse(v?.toString() ?? '');
      return (n != null && n > 0) ? n : null;
    }

    return StudioPlan(
      id: id,
      name: (j['name'] ?? '').toString(),
      quotaBytes: positive(j['quota_bytes']),
      durationDays: positive(j['duration_days']),
      expiryMode: StudioExpiryModeWire.from(
          policy['expiry_mode']?.toString()),
      dailyQuotaBytes: positive(policy['daily_quota_bytes']),
      reset: StudioResetPolicyWire.from(policy['reset']?.toString()),
      deviceLimit: positive(policy['device_limit']),
      connLimit: positive(policy['conn_limit']),
      ipLimit: positive(policy['ip_limit']),
      templateId: (j['template_id'] as String?)?.trim().isEmpty ?? true
          ? null
          : (j['template_id'] as String?),
      isDefault: j['is_default'] == true,
      archived: j['archived'] == true,
      createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
      updatedAt: (j['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, Object?> toBody() => <String, Object?>{
        'name': name,
        'quota_bytes': quotaBytes,
        'duration_days': durationDays,
        'expiry_mode': expiryMode.wire,
        'daily_quota_bytes': dailyQuotaBytes,
        'reset_policy': reset.wire,
        'device_limit': deviceLimit,
        'conn_limit': connLimit,
        'ip_limit': ipLimit,
        'template_id': templateId,
        'is_default': isDefault,
      };
}
