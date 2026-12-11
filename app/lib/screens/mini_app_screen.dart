import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../l10n/s.dart';
import '../ui/kit/ios_kit.dart';
import '../ui/theme/ios_palette.dart';

class MiniAppScreen extends StatefulWidget {
  const MiniAppScreen({super.key});

  @override
  State<MiniAppScreen> createState() => _MiniAppScreenState();
}

class _MiniAppScreenState extends State<MiniAppScreen> {
  static const _prefsKey = 'miniapp_favorites_v1';

  final _urlCtrl = TextEditingController();
  List<String> _favorites = [];
  bool _loading = true;

  String _t(String fa, String en) => S.isFa ? fa : en;

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList(_prefsKey) ?? <String>[];
    if (!mounted) return;
    setState(() {
      _favorites = raw;
      _loading = false;
    });
  }

  Future<void> _saveFavorites() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_prefsKey, _favorites);
  }

  String? _normalizeInput(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('@')) s = s.substring(1);
    if (!s.contains('://')) {
      if (s.startsWith('t.me/')) {
        s = 'https://$s';
      } else {
        s = 'https://t.me/$s';
      }
    }
    final uri = Uri.tryParse(s);
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri.toString();
  }

  Future<void> _openInTelegram(String? overrideUrl) async {
    final url = _normalizeInput(overrideUrl ?? _urlCtrl.text);
    if (url == null) {
      _toast(_t('لینک نامعتبر است', 'Invalid link'));
      return;
    }
    final uri = Uri.parse(url);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        _toast(_t('باز نشد. تلگرام نصب است؟', 'Failed. Is Telegram installed?'));
      }
    } catch (_) {
      _toast(_t('باز نشد. تلگرام نصب است؟', 'Failed. Is Telegram installed?'));
    }
  }

  void _openInApp(String? overrideUrl) {
    final url = _normalizeInput(overrideUrl ?? _urlCtrl.text);
    if (url == null) {
      _toast(_t('لینک نامعتبر است', 'Invalid link'));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _MiniAppWebView(url: url)),
    );
  }

  Future<void> _addFavorite() async {
    final url = _normalizeInput(_urlCtrl.text);
    if (url == null) {
      _toast(_t('لینک نامعتبر است', 'Invalid link'));
      return;
    }
    if (_favorites.contains(url)) return;
    setState(() => _favorites = <String>[url, ..._favorites]);
    await _saveFavorites();
  }

  Future<void> _removeFavorite(String url) async {
    setState(() => _favorites = _favorites.where((e) => e != url).toList());
    await _saveFavorites();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = IosPal.of(context);
    return IosScreen(
      title: S.t('home_miniapp'),
      onBack: () => Navigator.pop(context),
      children: [
        const SizedBox(height: 10),
        Text(
          _t(
            'لینک مینی‌اپ (مثل t.me/bot/app) را وارد کنید.',
            'Enter a Mini App link (e.g. t.me/bot/app).',
          ),
          style: TextStyle(color: pal.secondaryLabel, fontSize: 13),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _urlCtrl,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _openInTelegram(null),
          decoration: InputDecoration(
            hintText: 'https://t.me/...',
            filled: true,
            fillColor: pal.groupedBackground,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: () => _openInTelegram(null),
                child: Text(_t('باز در تلگرام', 'Open in Telegram')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _openInApp(null),
                child: Text(_t('داخل برنامه', 'In-app')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _addFavorite,
            icon: const Icon(Icons.star_border, size: 18),
            label: Text(_t('افزودن به علاقه‌مندی', 'Add to favorites')),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _t('علاقه‌مندی‌ها', 'Favorites'),
          style: TextStyle(fontWeight: FontWeight.w600, color: pal.label, fontSize: 15),
        ),
        const SizedBox(height: 8),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_favorites.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              _t('هنوز چیزی ذخیره نشده', 'No favorites yet'),
              style: TextStyle(color: pal.secondaryLabel),
            ),
          )
        else
          ..._favorites.map((url) {
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                  url.replaceFirst('https://', ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _removeFavorite(url),
                ),
                onTap: () {
                  _urlCtrl.text = url;
                  _openInTelegram(url);
                },
                onLongPress: () {
                  _urlCtrl.text = url;
                  _openInApp(url);
                },
              ),
            );
          }),
        const SizedBox(height: 12),
        Text(
          _t(
            'نکته: حالت داخل برنامه فقط برای مینی‌اپ‌های ساده کار می‌کند. برای بقیه از باز در تلگرام استفاده کنید.',
            'Note: In-app mode only works for simple Mini Apps. Use Open in Telegram for the rest.',
          ),
          style: TextStyle(color: pal.secondaryLabel, fontSize: 12),
        ),
      ],
    );
  }
}

class _MiniAppWebView extends StatefulWidget {
  final String url;
  const _MiniAppWebView({required this.url});

  @override
  State<_MiniAppWebView> createState() => _MiniAppWebViewState();
}

class _MiniAppWebViewState extends State<_MiniAppWebView> {
  late final WebViewController _controller;
  int _progress = 0;

  static const String _mockJs = r'''
(function(){
  if (window.Telegram && window.Telegram.WebApp) return;
  var noop = function(){};
  var btn = {
    isVisible:false, text:'', color:'#2481cc', textColor:'#ffffff',
    show:noop, hide:noop, enable:noop, disable:noop,
    setText:noop, onClick:noop, offClick:noop,
    showProgress:noop, hideProgress:noop, setParams:noop
  };
  var WebApp = {
    initData:'', initDataUnsafe:{}, version:'7.10', platform:'android',
    colorScheme:'light',
    themeParams:{
      bg_color:'#ffffff', text_color:'#000000', hint_color:'#999999',
      link_color:'#2481cc', button_color:'#2481cc', button_text_color:'#ffffff',
      secondary_bg_color:'#f1f1f1'
    },
    isExpanded:true,
    viewportHeight: window.innerHeight || 700,
    viewportStableHeight: window.innerHeight || 700,
    headerColor:'#ffffff', backgroundColor:'#ffffff',
    ready:noop, expand:noop, close:noop, sendData:noop,
    openLink:function(u){ try{ window.open(u,'_blank'); }catch(e){} },
    openTelegramLink:function(u){ try{ window.open(u,'_blank'); }catch(e){} },
    openInvoice:noop, showPopup:noop,
    showAlert:function(m){ try{ alert(m); }catch(e){} },
    showConfirm:function(m,cb){ try{ cb && cb(confirm(m)); }catch(e){} },
    enableClosingConfirmation:noop, disableClosingConfirmation:noop,
    setHeaderColor:noop, setBackgroundColor:noop,
    isVersionAtLeast:function(){ return true; },
    MainButton:Object.assign({},btn),
    SecondaryButton:Object.assign({},btn),
    BackButton:Object.assign({},btn),
    SettingsButton:Object.assign({},btn),
    HapticFeedback:{impactOccurred:noop,notificationOccurred:noop,selectionChanged:noop},
    CloudStorage:{
      setItem:function(k,v,cb){ try{ localStorage.setItem('tg_cs_'+k,v); cb&&cb(null,true);}catch(e){cb&&cb(e);} },
      getItem:function(k,cb){ try{ cb&&cb(null, localStorage.getItem('tg_cs_'+k)); }catch(e){cb&&cb(e);} },
      removeItem:function(k,cb){ try{ localStorage.removeItem('tg_cs_'+k); cb&&cb(null,true);}catch(e){cb&&cb(e);} },
      getKeys:function(cb){ try{ var keys=[]; for(var i=0;i<localStorage.length;i++){ var k=localStorage.key(i); if(k&&k.indexOf('tg_cs_')===0) keys.push(k.slice(6)); } cb&&cb(null,keys);}catch(e){cb&&cb(e);} }
    },
    onEvent:noop, offEvent:noop, postEvent:noop
  };
  window.Telegram = { WebApp: WebApp };
})();
''';

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (_) {
            _controller.runJavaScript(_mockJs);
          },
          onPageFinished: (_) {
            _controller.runJavaScript(_mockJs);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.url.replaceFirst('https://', ''),
          style: const TextStyle(fontSize: 14),
        ),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Column(
        children: [
          if (_progress > 0 && _progress < 100)
            LinearProgressIndicator(value: _progress / 100.0),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}
