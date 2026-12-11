import 'package:flutter/widgets.dart';

/// پل «بازگشت» بین صفحه‌ها و پوستهٔ تب‌ها.
///
/// قبلاً هر تب Navigator مستقل خودش را داشت و دکمهٔ بازگشت، تنها مسیر آن
/// Navigator را pop می‌کرد. نتیجه: Navigator خالی می‌شد و صفحهٔ سیاه
/// می‌ماند؛ چون تب هنوز در استک پوسته بود، هیچ راهی برای بازگشت نبود.
///
/// حالا یک قاعدهٔ روشن: اگر مسیری روی روت باز است، همان بسته می‌شود؛
/// وگرنه تب فعلی بسته می‌شود.
class AppNav {
  AppNav._();

  /// توسط AppShell ثبت می‌شود.
  static VoidCallback? onCloseTab;

  static void back(BuildContext context) {
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) {
      nav.pop();
      return;
    }
    onCloseTab?.call();
  }
}
