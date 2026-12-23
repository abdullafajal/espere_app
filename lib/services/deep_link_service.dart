import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../services/api_service.dart';
import '../services/cache_service.dart';
import '../utils/app_toast.dart';
import 'app_navigation.dart';

class DeepLinkService {
  static final _appLinks = AppLinks();
  static StreamSubscription? _linkSubscription;

  /// Completes when the splash screen has moved on to Home or Login. A link opened before that
  /// (cold start) waits: the splash replaces whatever is on top of it.
  static final Completer<void> _started = Completer<void>();
  static void appStarted() {
    if (!_started.isCompleted) _started.complete();
  }

  static Uri? _last;
  static DateTime _lastAt = DateTime(2000);
  static bool _lastInitial = false;

  static void init(GlobalKey<NavigatorState> navigatorKey) {
    // 1. Handle links when app is in background/foreground
    _linkSubscription = _appLinks.uriLinkStream.listen((uri) {
      _handleUri(uri, navigatorKey);
    });

    // 2. Handle link when app is closed (initial link)
    _appLinks.getInitialLink().then((uri) {
      if (uri != null) {
        _handleUri(uri, navigatorKey, initial: true);
      }
    });
  }

  static void dispose() {
    _linkSubscription?.cancel();
  }

  static Future<void> _handleUri(Uri uri, GlobalKey<NavigatorState> navigatorKey, {bool initial = false}) async {
    // The link that started the app arrives twice, once from the stream and once from getInitialLink.
    // The same link tapped again comes from the stream both times and is handled.
    final now = DateTime.now();
    if (uri == _last && initial != _lastInitial && now.difference(_lastAt).inMilliseconds < 3000) return;
    _last = uri;
    _lastAt = now;
    _lastInitial = initial;
    debugPrint('[DeepLink] Handling ${uri.path}');
    await _started.future;
    
    final path = uri.path;
    
    if (path.startsWith('/accounts/verify/')) {
      // Email verification link
    } else if (path.startsWith('/accounts/register/')) {
      navigatorKey.currentState?.pushNamed('/register');
    } else if (path.startsWith('/invite/')) {
      // Group invitation link
      final segments = uri.pathSegments;
      if (segments.length >= 2) {
        final token = segments[1];
        final ref = uri.queryParameters['ref'];
        // Always show the invite screen first.
        // The InviteScreen will handle the authentication check when they click "Accept".
        navigatorKey.currentState?.pushNamed('/invite', arguments: {'token': token, 'ref': ref});
      }
    } else if (path.startsWith('/add_friend/')) {
      final segments = uri.pathSegments;
      if (segments.length >= 2) {
        final username = segments[1];
        final isAuthenticated = await AuthService.isAuthenticated();
        if (isAuthenticated) {
          final res = await ApiService.inviteFriend(username);
          if (navigatorKey.currentContext != null) {
            if (res.isSuccess) {
              AppToast.success(navigatorKey.currentContext!, 'Friend request sent to $username!');
            } else {
              AppToast.error(navigatorKey.currentContext!, res.error ?? 'Error');
            }
          }
        } else {
          await CacheService.savePendingFriendInvite(username);
          navigatorKey.currentState?.pushNamed('/register');
        }
      }
    } else if (path.startsWith('/transaction/add')) {
      final type = uri.queryParameters['type'];
      navigatorKey.currentState?.pushNamed('/transaction/add', arguments: type);
    } else if (path.startsWith('/transactions/edit/')) {
      // "₹10 added to Food · Tap to edit": straight to that entry.
      final id = int.tryParse(uri.pathSegments.last);
      if (id != null && await AuthService.isAuthenticated()) AppNavigation.openEntry(id);
    } else if (path == '/transactions' || path.startsWith('/transactions/')) {
      // Opened from the home-screen widget's list button: show the transaction list.
      navigatorKey.currentState?.popUntil((route) => route.isFirst);
      AppNavigation.openTab(AppNavigation.tabTransactions);
    } else if (path.startsWith('/split/invitations')) {
      navigatorKey.currentState?.pushNamed('/split/invitations');
    }
  }
}
