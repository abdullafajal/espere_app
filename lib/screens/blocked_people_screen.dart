/// Settings → Blocked people: everyone you blocked, with a way to unblock.
library;

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../widgets/espere_header.dart';
import '../widgets/safety_sheets.dart';
import '../widgets/user_avatar.dart';

class BlockedPeopleScreen extends StatefulWidget {
  const BlockedPeopleScreen({super.key});

  @override
  State<BlockedPeopleScreen> createState() => _BlockedPeopleScreenState();
}

class _BlockedPeopleScreenState extends State<BlockedPeopleScreen> {
  /// Null while loading.
  List<Map<String, dynamic>>? _people;
  String? _error;
  int? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await ApiService.getBlockedUsers();
    if (!mounted) return;
    setState(() {
      _error = r.isSuccess ? null : (r.error ?? 'Could not load the list.');
      if (r.isSuccess) _people = r.data;
    });
  }

  Future<void> _unblock(Person p) async {
    setState(() => _busyId = p.id);
    final done = await unblockPerson(context, p);
    if (!mounted) return;
    setState(() {
      _busyId = null;
      if (done) _people?.removeWhere((u) => u['id'] == p.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            EspereHeader(title: 'Blocked people', onBack: () => Navigator.pop(context)),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _message(IconData icon, String title, String sub, {Widget? action}) => Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 80),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                child: Icon(icon, size: 30, color: AppColors.dark),
              ),
              const SizedBox(height: 14),
              Text(title, style: AppText.section, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(sub, style: AppText.rowSub.copyWith(fontSize: 13, height: 1.4), textAlign: TextAlign.center),
              if (action != null) ...[const SizedBox(height: 14), action],
            ],
          ),
        ),
      );

  Widget _pill(String label, VoidCallback? onTap) => Semantics(
        button: true,
        child: SpringPress(
          onTap: onTap,
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(19)),
            child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.dark)),
          ),
        ),
      );

  Widget _body() {
    final people = _people;
    if (people == null) {
      if (_error == null) return const Center(child: CircularProgressIndicator(color: AppColors.dark));
      return _message(Icons.wifi_off_rounded, "Couldn't load the list", _error!,
          action: _pill('Try again', () {
        setState(() => _error = null);
        _load();
      }));
    }
    if (people.isEmpty) {
      return _message(Icons.block_rounded, 'No one is blocked',
          'To block someone, open the ⋮ menu next to them in Friends or in a group\'s settings.');
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppRadius.xxl),
            boxShadow: AppShadows.card,
          ),
          child: Column(children: [for (final u in people) _row(u)]),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(6, 10, 6, 0),
          child: Text(
            "You can't send each other friend requests, group invites or reminders. Unblocking doesn't make you friends again.",
            style: AppText.rowSub,
          ),
        ),
      ],
    );
  }

  Widget _row(Map<String, dynamic> u) {
    final p = Person.of(u);
    if (p == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          UserAvatar(initial: u['initial'] ?? '?', avatarUrl: u['avatar_url'], size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.rowTitle),
                const SizedBox(height: 1),
                Text('@${u['username']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.rowSub),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _pill(_busyId == p.id ? 'Unblocking…' : 'Unblock', _busyId == null ? () => _unblock(p) : null),
        ],
      ),
    );
  }
}
