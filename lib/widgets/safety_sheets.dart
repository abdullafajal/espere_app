/// Blocking and reporting people (Friends, Split groups): the ⋮ items and their two sheets.
/// The rules live on the server (montra `split_expense/safety.py`): a block stops friend
/// requests, group invites and reminders both ways and never changes a balance.
library;

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../utils/app_toast.dart';
import 'spring_menu.dart';

/// Someone who can be blocked or reported.
class Person {
  final int id;
  final String name;
  const Person(this.id, this.name);

  /// From the server's user data; null without an id.
  static Person? of(Map<String, dynamic>? u) {
    final id = u?['id'];
    if (id is! int || id < 0) return null;
    return Person(id, (u!['display_name'] ?? u['username'] ?? 'this person').toString());
  }
}

/// Codes the server knows (`Report.REASONS`), in the order shown.
const reportReasons = <(String, String)>[
  ('spam', 'Spam or unwanted invites'),
  ('harassment', 'Harassment or bullying'),
  ('impersonation', 'Pretending to be someone else'),
  ('scam', 'Scam or fraud'),
  ('offensive', 'Offensive name, photo or text'),
  ('other', 'Something else'),
];

const reportNoteLimit = 500;

/// The ⋮ items for a person; pass picked values to [handleSafetyMenu].
List<SpringMenuItem<String>> safetyMenuItems({bool blocked = false}) => [
      const SpringMenuItem('report', Icons.flag_rounded, 'Report'),
      if (blocked)
        const SpringMenuItem('unblock', Icons.lock_open_rounded, 'Unblock')
      else
        const SpringMenuItem('block', Icons.block_rounded, 'Block', destructive: true),
    ];

/// Runs a picked item. True when who is blocked changed, so the screen reloads.
Future<bool> handleSafetyMenu(BuildContext context, String picked, Person person,
    {int? groupId, bool blocked = false}) async {
  switch (picked) {
    case 'block':
      return showBlockSheet(context, person);
    case 'unblock':
      return unblockPerson(context, person);
    case 'report':
      return showReportSheet(context, person, groupId: groupId, blocked: blocked);
  }
  return false;
}

Future<bool> unblockPerson(BuildContext context, Person person) async {
  final r = await ApiService.unblockUser(person.id);
  if (!context.mounted) return r.isSuccess;
  if (r.isSuccess) {
    AppHaptics.confirm();
    AppToast.success(context, '${person.name} is unblocked.');
  } else {
    AppToast.error(context, r.error ?? 'Could not unblock.');
  }
  return r.isSuccess;
}

/// True once the person is blocked.
Future<bool> showBlockSheet(BuildContext context, Person person) async =>
    await _show<bool>(context, _BlockSheet(person)) ?? false;

/// True when the person was blocked along with the report.
Future<bool> showReportSheet(BuildContext context, Person person, {int? groupId, bool blocked = false}) async =>
    await _show<bool>(context, _ReportSheet(person, groupId: groupId, blocked: blocked)) ?? false;

Future<T?> _show<T>(BuildContext context, Widget sheet) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => sheet,
    );

class _SheetFrame extends StatelessWidget {
  final String title;
  final String sub;
  final List<Widget> children;
  const _SheetFrame({required this.title, required this.sub, required this.children});

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final bottom = MediaQuery.of(context).padding.bottom;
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
            Text(title, style: AppText.screenTitle),
            const SizedBox(height: 6),
            Text(sub, style: AppText.rowSub.copyWith(fontSize: 13.5, height: 1.4)),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _MainButton extends StatelessWidget {
  final String label;
  final bool busy;
  final VoidCallback? onTap;
  const _MainButton(this.label, {required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return Semantics(
      button: true,
      enabled: on && !busy,
      child: SpringPress(
        haptic: HapticKind.none,
        onTap: busy ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: AppMotion.easeOut,
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? AppColors.dark : AppColors.border,
            borderRadius: BorderRadius.circular(27),
          ),
          child: busy
              ? const SizedBox(
                  width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: on ? Colors.white : AppColors.muted,
                  ),
                ),
        ),
      ),
    );
  }
}

class _BlockSheet extends StatefulWidget {
  final Person person;
  const _BlockSheet(this.person);

  @override
  State<_BlockSheet> createState() => _BlockSheetState();
}

class _BlockSheetState extends State<_BlockSheet> {
  bool _busy = false;

  Future<void> _block() async {
    setState(() => _busy = true);
    final r = await ApiService.blockUser(widget.person.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.isSuccess) {
      AppToast.error(context, r.error ?? 'Could not block.');
      return;
    }
    AppHaptics.confirm();
    AppToast.success(context, '${widget.person.name} is blocked.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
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
    return _SheetFrame(
      title: 'Block ${widget.person.name}?',
      sub: "They won't be told. You can unblock them any time in Settings, Blocked people.",
      children: [
        point(Icons.notifications_off_rounded,
            "You can't send each other friend requests, group invites or reminders."),
        point(Icons.person_remove_rounded, 'If you are friends, you stop being friends.'),
        point(Icons.group_rounded,
            'Groups you share stay as they are. Every balance stays the same, and you can still settle up.'),
        const SizedBox(height: 20),
        _MainButton('Block', busy: _busy, onTap: _block),
        const SizedBox(height: 8),
        Center(
          child: SpringPress(
            onTap: () => Navigator.pop(context),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Text('Cancel', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReportSheet extends StatefulWidget {
  final Person person;
  final int? groupId;
  final bool blocked;
  const _ReportSheet(this.person, {this.groupId, this.blocked = false});

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _note = TextEditingController();
  String? _reason;
  bool _alsoBlock = false;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final r = await ApiService.reportUser(
      widget.person.id,
      reason: _reason!,
      note: _note.text.trim(),
      groupId: widget.groupId,
      block: _alsoBlock,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.isSuccess) {
      AppToast.error(context, r.error ?? 'Could not send the report.');
      return;
    }
    AppHaptics.confirm();
    AppToast.success(
        context, _alsoBlock ? 'Report sent. ${widget.person.name} is blocked.' : 'Report sent. Thank you.');
    Navigator.pop(context, _alsoBlock);
  }

  Widget _choice(String label, bool on, VoidCallback onTap, {bool square = false}) => Semantics(
        button: true,
        selected: on,
        child: SpringPress(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            color: AppColors.card,
            child: Row(
              children: [
                Expanded(child: Text(label, style: AppText.rowTitle)),
                const SizedBox(width: 12),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: AppMotion.easeOut,
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: on ? AppColors.dark : AppColors.card,
                    border: Border.all(color: on ? AppColors.dark : AppColors.mutedLight, width: 1.5),
                    borderRadius: BorderRadius.circular(square ? 8 : 12),
                  ),
                  child: on ? Icon(Icons.check_rounded, size: 16, color: AppColors.accent) : null,
                ),
              ],
            ),
          ),
        ),
      );

  Widget _panel(List<Widget> rows) => Container(
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(AppRadius.xxl)),
        child: Column(children: rows),
      );

  @override
  Widget build(BuildContext context) {
    final name = widget.person.name;
    return _SheetFrame(
      title: 'Report $name',
      sub: "This goes to the Espere team. $name won't be told. What is wrong?",
      children: [
        _panel([
          for (final (code, label) in reportReasons)
            _choice(label, _reason == code, () => setState(() => _reason = code)),
        ]),
        const SizedBox(height: 14),
        const Text('Add a note (optional)', style: AppText.label),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          minLines: 2,
          maxLines: 4,
          maxLength: reportNoteLimit,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'What happened?'),
        ),
        if (!widget.blocked) ...[
          const SizedBox(height: 4),
          _panel([
            _choice('Also block $name', _alsoBlock, () => setState(() => _alsoBlock = !_alsoBlock), square: true),
          ]),
        ],
        const SizedBox(height: 16),
        _MainButton(_reason == null ? 'Choose a reason' : 'Send report',
            busy: _busy, onTap: _reason == null ? null : _send),
      ],
    );
  }
}
