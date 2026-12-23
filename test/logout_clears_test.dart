import 'dart:io';

import 'package:espere_app/services/cache_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('logging out removes everything personal and keeps the phone settings', () async {
    const personal = [
      'cache_dashboard', 'cache_transactions', 'cache_categories', 'cache_budgets', 'cache_savings',
      'cache_split_groups', 'cache_user', 'cache_reports', 'cache_friends', 'cache_notifications',
      'cache_something_new', 'sync_queue', 'sync_failed_items', 'place_names',
      'keep_done', 'keep_skips_2026-12',
    ];
    const kept = ['cache_pending_group_invite', 'cache_pending_friend_invite', 'base_url', 'places_on'];
    SharedPreferences.setMockInitialValues({for (final k in [...personal, ...kept]) k: 'x'});
    await CacheService.clearAll();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), kept.toSet());
  });

  test('the offline copy stays out of Google backups', () {
    const dir = 'android/app/src/main/res/xml';
    final cloud = File('$dir/data_extraction_rules.xml').readAsStringSync().split('</cloud-backup>').first;
    final old = File('$dir/backup_rules.xml').readAsStringSync();
    for (final rules in [cloud, old]) {
      expect(rules, contains('path="FlutterSharedPreferences.xml"'));
      expect(rules, contains('path="HomeWidgetPreferences.xml"'));
    }
  });
}
