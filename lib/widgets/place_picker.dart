/// "Add a place" to an entry that has none: where you are now, a place you spent at before, or
/// one typed by name.
library;

import 'package:flutter/material.dart';

import '../models/transaction.dart';
import '../services/cache_service.dart';
import '../services/places.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';

/// The place picked, or null when closed.
Future<PlaceFix?> showPlacePicker(BuildContext context) async {
  final cached = await CacheService.getCachedTransactions();
  final before = PlaceGroup.of([
    for (final t in (cached?['transactions'] as List?) ?? const [])
      if (t is Map) TransactionModel.fromJson(Map<String, dynamic>.from(t)),
  ]).where((g) => g.name != 'Pinned place').toList()
    // Where you go most is the likeliest.
    ..sort((a, b) => b.count.compareTo(a.count));
  if (!context.mounted) return null;
  return showModalBottomSheet<PlaceFix>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl))),
    builder: (_) => _PlacePicker(before),
  );
}

class _PlacePicker extends StatefulWidget {
  final List<PlaceGroup> before;
  const _PlacePicker(this.before);

  @override
  State<_PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends State<_PlacePicker> {
  final _text = TextEditingController();

  /// What is being looked for: 'here' or 'name' (null: nothing).
  String? _looking;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _find(String what, Future<PlaceFix?> Function() look, String notFound) async {
    if (_looking != null) return;
    AppHaptics.tap();
    setState(() {
      _looking = what;
      _problem = null;
    });
    final p = await look();
    if (!mounted) return;
    if (p != null) {
      Navigator.pop(context, p);
      return;
    }
    setState(() {
      _looking = null;
      _problem = notFound;
    });
  }

  void _here() => _find('here', Places.here, "Couldn't find where you are. Check that Location is on.");

  void _byName() {
    final n = _text.text.trim();
    if (n.isEmpty) return;
    FocusScope.of(context).unfocus();
    _find('name', () => Places.search(n), 'No place found for "$n". Add the city, or check your internet.');
  }

  Widget _row(IconData icon, String title, String? sub, VoidCallback onTap, {bool busy = false}) => SpringPress(
        onTap: onTap,
        haptic: HapticKind.none,
        scale: 0.98,
        child: Container(
          color: Colors.transparent,
          constraints: const BoxConstraints(minHeight: 60),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                child: Icon(icon, size: 19, color: AppColors.dark),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(busy ? 'Finding…' : title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.rowTitle),
                    if (sub != null) Text(sub, style: AppText.rowSub),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final q = _text.text.trim();
    final list = widget.before.where((g) => g.name.toLowerCase().contains(q.toLowerCase())).take(q.isEmpty ? 6 : 4);
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: media.size.height * 0.8),
        child: SingleChildScrollView(
          physics: const EspereScrollPhysics(),
          padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + media.padding.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(
                      color: AppColors.mutedLight.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(3)),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Where did you spend this?',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: AppColors.text)),
              const SizedBox(height: 14),
              TextField(
                controller: _text,
                maxLength: 120,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() => _problem = null),
                onSubmitted: (_) => _byName(),
                decoration: const InputDecoration(hintText: 'e.g. CD Chowk, Gurugram', counterText: ''),
              ),
              if (_problem != null) ...[
                const SizedBox(height: 8),
                Semantics(liveRegion: true, child: Text(_problem!, style: AppText.rowSub.copyWith(color: AppColors.text))),
              ],
              const SizedBox(height: 8),
              if (q.isNotEmpty)
                _row(Icons.search_rounded, 'Use "$q"', 'Finds it on the map', _byName, busy: _looking == 'name')
              else
                _row(Icons.my_location_rounded, 'Where I am now', 'If you are still there', _here, busy: _looking == 'here'),
              if (list.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text('PLACES YOU SPENT AT', style: AppText.label),
                const SizedBox(height: 4),
                for (final g in list)
                  _row(Icons.place_rounded, g.name, '${g.count} ${g.count == 1 ? 'entry' : 'entries'}', () {
                    if (_looking != null) return;
                    AppHaptics.tap();
                    Navigator.pop(context, PlaceFix(g.latitude, g.longitude, g.name));
                  }),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
