/// یک حساب کلادفلر که کاربر خودش ساخته است، با توکن API خودش.
/// توکن فقط در حافظهٔ برنامه و روی دیسک همین گوشی می‌ماند.
class CfAccount {
  final String accountId;
  final String name;
  final String token;
  final String subdomain;

  const CfAccount({
    required this.accountId,
    required this.name,
    required this.token,
    this.subdomain = '',
  });

  bool get isReady => accountId.isNotEmpty && token.isNotEmpty;

  CfAccount copyWith({String? name, String? subdomain}) => CfAccount(
        accountId: accountId,
        name: name ?? this.name,
        token: token,
        subdomain: subdomain ?? this.subdomain,
      );

  Map<String, Object?> toJson() => {
        'id': accountId,
        'n': name,
        't': token,
        's': subdomain,
      };

  static CfAccount fromJson(Map<String, Object?> o) => CfAccount(
        accountId: (o['id'] ?? '') as String,
        name: (o['n'] ?? '') as String,
        token: (o['t'] ?? '') as String,
        subdomain: (o['s'] ?? '') as String,
      );
}
