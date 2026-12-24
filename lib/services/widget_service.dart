import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

/// Espere's home-screen widget (Android: `QuickAddWidgetProvider.kt` and `widget/`). It counts its
/// numbers itself from the entries saved on the phone and takes its colour from the saved accent;
/// the app only tells it when to look again.
class WidgetService {
  /// The full name: the Play build's app id (`in.espere.app`) is not the code's package.
  static const androidName = 'com.example.espere_app.QuickAddWidgetProvider';

  /// Entries, the currency or the colour changed: draw the widget again.
  static Future<void> refresh() async {
    try {
      await HomeWidget.updateWidget(qualifiedAndroidName: androidName);
    } catch (e) {
      debugPrint('[Widget] Refresh failed: $e');
    }
  }

  /// Logged out or account deleted: the person's numbers are gone from the phone, so also from the
  /// widget. The other keys were kept by versions before 1.12.
  static Future<void> clear() async {
    try {
      for (final key in const [
        'currency_symbol', 'total_balance', 'total_income', 'total_expense', 'total_savings', 'cached_categories_json',
        'widget_total_spend', 'widget_total_income', 'widget_today_spend', 'widget_avg_daily',
      ]) {
        await HomeWidget.saveWidgetData<String>(key, null);
      }
    } catch (e) {
      debugPrint('[Widget] Clear failed: $e');
    }
    await refresh();
  }
}
