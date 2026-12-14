import '../models/studio_draft.dart';
import '../models/studio_spec.dart';
import 'studio_builder.dart';

/// الگوی `uri_template` یک کانفیگ.
///
/// ورکر هیچ لینکی نمی‌سازد: یک الگو را می‌گیرد و پنج جای‌نگهدار را در آن
/// می‌گذارد. الگو هم اینجا با ساختن یک لینک واقعی از مقادیر نگهبان ساخته
/// می‌شود، نه با نوشتن دستی شکل URI؛ پس هر تغییری در ترتیب پارامترها یا
/// رمزگذاری خودکار به الگو هم می‌رسد.
class StudioTemplates {
  StudioTemplates._();

  static const String _cred = 'AAcredAA';
  static const String _host = 'AAhostAA';
  static const String _sni = 'AAsniAA';
  static const String _path = 'AApathAA';
  static const String _remark = 'AAremarkAA';
  static const int _portSentinel = 64999;

  /// الگوی یک شکل با مقدارهای پیش‌فرضش.
  static String templateFor(ConfigDraft draft) {
    final transport = draft.shape.transport == TransportType.xhttp
        ? const TransportProfile(
            TransportType.xhttp,
            settings: <String, String>{
              'path': _path,
              'host': _sni,
              'mode': 'packet-up',
            },
          )
        : const TransportProfile(
            TransportType.ws,
            settings: <String, String>{'path': _path, 'host': _sni},
          );
    final spec = ConfigSpec(
      protocol: ProtocolProfile(draft.shape.protocol, _cred),
      transport: transport,
      security: SecurityProfile(
        SecurityType.tls,
        sni: _sni,
        fingerprint: draft.fingerprint.wire,
        // روی WebSocket هیچ ALPN نمی‌نشیند؛ همان‌جا هم فقط HTTP/1.1 ممکن است.
        alpn: draft.shape.alpnIsAChoice ? draft.alpn.alpns : const <String>[],
      ),
      // سرصفحهٔ Host یک WebSocket باید همان نامی باشد که دست‌دادن TLS
      // خواسته، نه نشانی خامی که به آن وصل می‌شویم.
      host: _host,
      port: _portSentinel,
      remark: _remark,
    );
    return _toTemplate(StudioBuilder.buildUri(spec));
  }

  static String _toTemplate(String uri) => uri
      .replaceAll(_cred, '{{cred}}')
      .replaceAll(':$_portSentinel', ':{{port}}')
      .replaceAll(_host, '{{host}}')
      .replaceAll(_sni, '{{sni}}')
      .replaceAll(_path, '{{path}}')
      .replaceAll(_remark, '{{remark}}');

  /// هر جای‌نگهدار باید درست در الگو نشسته باشد. نگهبانِ جامانده یعنی
  /// کانفیگی که `AAsniAA` را جای نام سرور می‌فرستد و هرگز وصل نمی‌شود.
  static bool isWellFormed(String template) =>
      !template.contains('AA') &&
      template.contains('{{cred}}') &&
      template.contains('{{host}}') &&
      template.contains('{{port}}');

  /// الگو را با مقدارهای واقعی پر می‌کند.
  static String render(
    String template, {
    required String credential,
    required String host,
    required int port,
    String? sni,
    String path = '/',
    String remark = '',
  }) =>
      template
          .replaceAll('{{cred}}', StudioBuilder.enc(credential))
          .replaceAll('{{host}}', host)
          .replaceAll('{{port}}', '$port')
          .replaceAll('{{sni}}', StudioBuilder.enc(sni ?? host))
          .replaceAll('{{path}}', StudioBuilder.enc(path))
          .replaceAll('{{remark}}', StudioBuilder.enc(remark));
}
