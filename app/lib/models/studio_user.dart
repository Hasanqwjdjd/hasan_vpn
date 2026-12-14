/// یک کاربر Config Studio، آن‌گونه که صفحه لازم دارد — نه آن‌گونه که سیم می‌فرستد.
///
/// پورت `domain/StudioModels.kt`. دو قاعده در همهٔ این مدل‌ها هست و هر دو از یک
/// خرابی واقعی آمده‌اند:
///
///  * **بایت، نه گیگابایت اعشاری.** ۳۰ گیگابایت را با `double` نمی‌شود دقیق
///    نشان داد؛ کسی که ۳۰ گرفته و ۲۹٫۷ می‌بیند یک پرسش دارد که گران‌تر از
///    نگه‌داشتن یک `int` است.
///  * **میلی‌ثانیهٔ مطلق، نه «روز از زمان ساخت».** با شمارش از ساخت، تمدید
///    بدون حذف و ساختن دوبارهٔ کاربر ممکن نبود — و آن یعنی از دست دادن لینک او.
library;

enum StudioUserStatus {
  active,
  disabled,
  expired,
  deleted,
  unknown;

  static StudioUserStatus from(String? s) {
    switch (s?.toLowerCase()) {
      case 'active':
        return StudioUserStatus.active;
      case 'disabled':
        return StudioUserStatus.disabled;
      case 'expired':
        return StudioUserStatus.expired;
      case 'deleted':
        return StudioUserStatus.deleted;
      default:
        return StudioUserStatus.unknown;
    }
  }
}

enum StudioExpiryMode {
  absolute,
  onFirstConnect;

  String get wire =>
      this == StudioExpiryMode.onFirstConnect ? 'on_first_connect' : 'absolute';

  static StudioExpiryMode from(String? s) => s == 'on_first_connect'
      ? StudioExpiryMode.onFirstConnect
      : StudioExpiryMode.absolute;
}

enum StudioResetPolicy {
  none,
  daily,
  weekly,
  monthly;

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

/// آیا سقف‌ها واقعاً اعمال می‌شوند.
///
/// از خود نصب خوانده می‌شود، نه فرض: محدودیت دستگاه به Durable Object نیاز دارد
/// و ممکن است نصب نشده باشد. سقفی که «کار می‌کند» کشیده شود و فقط ثبت شود،
/// بدتر از سقفی است که «فقط ثبت می‌شود» کشیده شود.
enum StudioEnforcement {
  strict,
  soft;

  static StudioEnforcement from(String? s) =>
      s == 'strict' ? StudioEnforcement.strict : StudioEnforcement.soft;
}

class StudioPolicy {
  const StudioPolicy({
    this.expiryMode = StudioExpiryMode.absolute,
    this.expiresAt,
    this.activationDays,
    this.firstConnectAt,
    this.quotaBytes,
    this.dailyQuotaBytes,
    this.reset = StudioResetPolicy.none,
    this.quotaResetAt,
    this.deviceLimit,
    this.connLimit,
    this.ipLimit,
    this.enforcement = StudioEnforcement.soft,
  });

  final StudioExpiryMode expiryMode;
  final int? expiresAt;
  final int? activationDays;
  final int? firstConnectAt;
  final int? quotaBytes;
  final int? dailyQuotaBytes;
  final StudioResetPolicy reset;
  final int? quotaResetAt;
  final int? deviceLimit;
  final int? connLimit;
  final int? ipLimit;
  final StudioEnforcement enforcement;

  bool get isUnlimitedVolume => quotaBytes == null || quotaBytes! <= 0;
  bool get isNeverExpiring => expiresAt == null || expiresAt! <= 0;

  /// بدنهٔ `policy` در create و patch. فیلد `null` فرستاده نمی‌شود تا PATCH
  /// جزئی بماند.
  ///
  /// [clear] فیلدهایی است که باید صریحاً `null` بروند: «این سقف را بردار». بدون
  /// آن، سقفی که یک بار گذاشته شد هرگز برداشته نمی‌شد.
  Map<String, Object?> toBody({Set<String> clear = const {}}) {
    final out = <String, Object?>{
      'expiry_mode': expiryMode.wire,
      'reset': reset.name,
      'enforcement': enforcement.name,
    };
    void put(String key, int? value) {
      if (clear.contains(key)) {
        out[key] = null;
      } else if (value != null && value > 0) {
        out[key] = value;
      }
    }

    put('expires_at', expiresAt);
    put('activation_days', activationDays);
    put('quota_bytes', quotaBytes);
    put('daily_quota_bytes', dailyQuotaBytes);
    put('device_limit', deviceLimit);
    put('conn_limit', connLimit);
    put('ip_limit', ipLimit);
    return out;
  }

  /// از سیم. صفر یعنی «هرگز» و در مدل `null` است، وگرنه هر نمایش تاریخ آن را
  /// ۱۹۷۰ می‌خواند.
  static StudioPolicy fromWire(Map<String, Object?>? j) {
    if (j == null) return const StudioPolicy();
    int? positive(String key) {
      final v = j[key];
      if (v is num && v > 0) return v.toInt();
      if (v is String) {
        final n = int.tryParse(v);
        if (n != null && n > 0) return n;
      }
      return null;
    }

    return StudioPolicy(
      expiryMode: StudioExpiryMode.from(j['expiry_mode']?.toString()),
      expiresAt: positive('expires_at'),
      activationDays: positive('activation_days'),
      firstConnectAt: positive('first_connect_at'),
      quotaBytes: positive('quota_bytes'),
      dailyQuotaBytes: positive('daily_quota_bytes'),
      reset: StudioResetPolicy.from(j['reset']?.toString()),
      quotaResetAt: positive('quota_reset_at'),
      deviceLimit: positive('device_limit'),
      connLimit: positive('conn_limit'),
      ipLimit: positive('ip_limit'),
      enforcement: StudioEnforcement.from(j['enforcement']?.toString()),
    );
  }
}

class StudioUsage {
  const StudioUsage({this.usedBytes = 0, this.dailyUsedBytes = 0});

  final int usedBytes;
  final int dailyUsedBytes;

  /// `null` وقتی سهمی نیست که کسر بسازیم — نه صفر، که میلهٔ خالی می‌کشد.
  double? fractionOf(int? quotaBytes) {
    if (quotaBytes == null || quotaBytes <= 0) return null;
    return (usedBytes / quotaBytes).clamp(0.0, 1.0);
  }

  int? remainingOf(int? quotaBytes) {
    if (quotaBytes == null || quotaBytes <= 0) return null;
    final left = quotaBytes - usedBytes;
    return left < 0 ? 0 : left;
  }
}

enum StudioStoppedReason { disabled, expired, outOfVolume, deleted }

class StudioUser {
  const StudioUser({
    required this.id,
    required this.username,
    this.credential,
    this.status = StudioUserStatus.unknown,
    this.note,
    this.tags = const <String>[],
    this.planId,
    this.policy = const StudioPolicy(),
    this.usage = const StudioUsage(),
    this.createdAt,
    this.updatedAt = 0,
    this.deletedAt,
    this.lastActiveAt,
    this.locations = const <String>[],
    this.ports = const <int>[],
    this.installationId = '',
  });

  final String id;
  final String username;
  final String? credential;
  final StudioUserStatus status;
  final String? note;
  final List<String> tags;
  final String? planId;
  final StudioPolicy policy;
  final StudioUsage usage;
  final String? createdAt;
  final int updatedAt;
  final int? deletedAt;
  final int? lastActiveAt;
  final List<String> locations;
  final List<int> ports;
  final String installationId;

  bool get isDeleted => deletedAt != null && deletedAt! > 0;

  /// چرا این کاربر ایستاده، یا `null`. ترتیب بر اساس کاری است که می‌شود کرد.
  StudioStoppedReason? stoppedReason({int? now}) {
    final t = now ?? DateTime.now().millisecondsSinceEpoch;
    if (isDeleted) return StudioStoppedReason.deleted;
    if (status == StudioUserStatus.disabled) return StudioStoppedReason.disabled;
    final exp = policy.expiresAt;
    if (exp != null && exp > 0 && t > exp) return StudioStoppedReason.expired;
    final quota = policy.quotaBytes;
    if (quota != null && quota > 0 && usage.usedBytes >= quota) {
      return StudioStoppedReason.outOfVolume;
    }
    return null;
  }

  /// روزهای باقی‌مانده، از گرد کردن به بالا. `null` یعنی هرگز تمام نمی‌شود.
  int? daysLeft({int? now}) {
    final exp = policy.expiresAt;
    if (exp == null || exp <= 0) return null;
    final t = now ?? DateTime.now().millisecondsSinceEpoch;
    final ms = exp - t;
    if (ms <= 0) return 0;
    return (ms / Duration.millisecondsPerDay).ceil();
  }

  static StudioUser? fromWire(Map<String, Object?> j, String installationId) {
    final id = (j['id'] ?? '').toString();
    if (id.isEmpty) return null;
    int? positive(String key) {
      final v = j[key];
      if (v is num && v > 0) return v.toInt();
      return null;
    }

    final usage = j['usage'];
    return StudioUser(
      id: id,
      username: (j['username'] ?? '').toString(),
      credential: (j['credential'] as String?)?.trim().isEmpty ?? true
          ? null
          : j['credential'] as String?,
      status: StudioUserStatus.from(j['status']?.toString()),
      note: (j['note'] as String?)?.trim().isEmpty ?? true
          ? null
          : j['note'] as String?,
      tags: [
        for (final t in (j['tags'] as List?) ?? const [])
          if (t.toString().isNotEmpty) t.toString(),
      ],
      planId: (j['plan_id'] as String?)?.trim().isEmpty ?? true
          ? null
          : j['plan_id'] as String?,
      policy: StudioPolicy.fromWire(
          (j['policy'] as Map?)?.cast<String, Object?>()),
      usage: usage is Map
          ? StudioUsage(
              usedBytes: (usage['used_bytes'] as num?)?.toInt() ?? 0,
              dailyUsedBytes:
                  (usage['daily_used_bytes'] as num?)?.toInt() ?? 0,
            )
          : const StudioUsage(),
      createdAt: j['created_at']?.toString(),
      updatedAt: (j['updated_at'] as num?)?.toInt() ?? 0,
      deletedAt: positive('deleted_at'),
      lastActiveAt: positive('last_active_at'),
      locations: [
        for (final l in (j['locations'] as List?) ?? const [])
          if (l.toString().length == 2) l.toString(),
      ],
      ports: [
        for (final p in (j['ports'] as List?) ?? const [])
          if (p is num && p >= 1 && p <= 65535) p.toInt(),
      ],
      installationId: installationId,
    );
  }
}

/// خلاصهٔ یک نصب، از `/v1/dashboard`.
class StudioDashboard {
  const StudioDashboard({
    this.total = 0,
    this.active = 0,
    this.expiringSoon = 0,
    this.expired = 0,
    this.overQuota = 0,
    this.online,
    this.enforcement = StudioEnforcement.soft,
  });

  final int total;
  final int active;
  final int expiringSoon;
  final int expired;
  final int overQuota;

  /// `null` یعنی این موتور نمی‌تواند پاسخ دهد — نه صفر.
  final int? online;
  final StudioEnforcement enforcement;

  static StudioDashboard fromWire(Map<String, Object?> j) {
    final users = (j['users'] as Map?)?.cast<String, Object?>() ?? const {};
    int n(String key) => (users[key] as num?)?.toInt() ?? 0;
    final online = j['online'];
    return StudioDashboard(
      total: n('total'),
      active: n('active'),
      expiringSoon: n('expiring_soon'),
      expired: n('expired'),
      overQuota: n('over_quota'),
      online: online is num ? online.toInt() : null,
      enforcement: StudioEnforcement.from(j['enforcement']?.toString()),
    );
  }
}

class StudioUserPage {
  const StudioUserPage({this.items = const <StudioUser>[], this.nextCursor});
  final List<StudioUser> items;
  final String? nextCursor;
}

/// لینک اشتراک یک کاربر.
class StudioSubscription {
  const StudioSubscription({required this.url, this.pageUrl});
  final String url;
  final String? pageUrl;

  static StudioSubscription? fromWire(Map<String, Object?> j) {
    final url = (j['url'] ?? '').toString();
    if (url.isEmpty) return null;
    final page = (j['page_url'] ?? '').toString();
    return StudioSubscription(url: url, pageUrl: page.isEmpty ? null : page);
  }
}
