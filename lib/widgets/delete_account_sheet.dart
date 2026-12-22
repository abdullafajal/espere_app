/// Settings → Delete account: what goes, the 30 days to change your mind, and a typed
/// "DELETE" to confirm. Resolves to the date the account will be deleted, or null.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../utils/app_toast.dart';

Future<DateTime?> showDeleteAccountSheet(BuildContext context) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _DeleteAccountSheet(),
  );
}

class _DeleteAccountSheet extends StatefulWidget {
  const _DeleteAccountSheet();

  @override
  State<_DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends State<_DeleteAccountSheet> {
  final _c = TextEditingController();
  bool _busy = false;

  bool get _typed => _c.text.trim().toUpperCase() == 'DELETE';

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (!_typed || _busy) return;
    setState(() => _busy = true);
    AppHaptics.warn();
    final r = await ApiService.deleteAccount();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.isSuccess) {
      AppToast.error(context, r.error ?? 'Could not delete the account.');
      return;
    }
    final when = DateTime.tryParse('${r.data?['delete_on']}')?.toLocal() ??
        DateTime.now().add(const Duration(days: 30));
    Navigator.pop(context, when);
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final bottom = MediaQuery.of(context).padding.bottom;
    final on = DateFormat('d MMMM').format(DateTime.now().add(const Duration(days: 30)));
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                child: Icon(icon, size: 17, color: AppColors.dark),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(text, style: const TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.text)),
                ),
              ),
            ],
          ),
        );
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
      ),
      padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + (inset > 0 ? inset : bottom)),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(3)),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Delete your account?', style: AppText.screenTitle),
            const SizedBox(height: 6),
            Text(
              'You have 30 days to change your mind. Sign in before $on and your account stays, '
              'with everything in it.',
              style: AppText.rowSub.copyWith(fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 6),
            point(Icons.logout_rounded, 'You are signed out on every phone right away.'),
            point(Icons.receipt_long_rounded,
                'After 30 days we delete your entries, budgets, savings, places and photo for good.'),
            point(Icons.group_rounded,
                'Split groups you made are deleted. In other groups, what you paid or owe is removed, so their totals change.'),
            point(Icons.download_rounded, 'Want a copy first? Export your entries from Activity before you go.'),
            const SizedBox(height: 18),
            const Text('Type DELETE to confirm', style: AppText.label),
            const SizedBox(height: 8),
            TextField(
              controller: _c,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _delete(),
              decoration: const InputDecoration(hintText: 'DELETE'),
            ),
            const SizedBox(height: 16),
            Semantics(
              button: true,
              enabled: _typed && !_busy,
              child: SpringPress(
                haptic: HapticKind.none,
                onTap: _typed && !_busy ? _delete : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: AppMotion.easeOut,
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _typed ? AppColors.dark : AppColors.border,
                    borderRadius: BorderRadius.circular(27),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(
                          'Delete my account',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: _typed ? Colors.white : AppColors.mutedLight,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: SpringPress(
                onTap: () => Navigator.pop(context),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Text('Keep my account', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
