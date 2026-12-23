/// Settings → End-to-end encryption: what it does, the recovery code (shown, then checked by
/// typing a part of it), and the locking itself. On a new phone it asks for the code.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/vault/vault.dart';
import '../services/vault/vault_crypto.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../utils/app_toast.dart';
import '../widgets/espere_header.dart';
import '../widgets/progress_bar.dart';
import '../widgets/ui_kit.dart';

Future<void> openEncryption(BuildContext context) =>
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const EncryptionScreen()));

/// Logging out takes the key off this phone: only the recovery code opens the entries again.
Future<bool> askBeforeLogout(BuildContext context) async {
  final leave = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => Container(
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
      ),
      padding: EdgeInsets.fromLTRB(20, 24, 20, 16 + MediaQuery.of(context).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Do you have your recovery code?', style: AppText.screenTitle),
          const SizedBox(height: 6),
          Text(
            "Your entries are encrypted, and logging out removes the key from this phone. Without the code you can't open them again, and we can't help.",
            style: AppText.rowSub.copyWith(fontSize: 13.5, height: 1.45),
          ),
          const SizedBox(height: 20),
          _BigButton('I have it, log out', onTap: () => Navigator.pop(context, true)),
          const SizedBox(height: 4),
          Center(
            child: SpringPress(
              onTap: () => Navigator.pop(context, false),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Text('Get a new code first', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ],
      ),
    ),
  );
  if (leave == false && context.mounted) await openEncryption(context);
  return leave == true;
}

/// On Home while this phone can't open the entries.
class EncryptionPill extends StatelessWidget {
  const EncryptionPill({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Vault.state,
        builder: (context, state, _) => switch (state) {
          VaultState.locked || VaultState.erased => Semantics(
              button: true,
              child: SpringPress(
                onTap: () => openEncryption(context),
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: AppColors.dark,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: AppShadows.card,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_rounded, size: 17, color: AppColors.accent),
                      const SizedBox(width: 8),
                      Text(
                        state == VaultState.locked ? 'Enter your recovery code' : 'Your entries were deleted',
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          _ => const SizedBox.shrink(),
        },
      );
}

enum _Step { start, code, check, working, lost }

class EncryptionScreen extends StatefulWidget {
  const EncryptionScreen({super.key});

  @override
  State<EncryptionScreen> createState() => _EncryptionScreenState();
}

class _EncryptionScreenState extends State<EncryptionScreen> {
  final _c = TextEditingController();
  _Step _step = _Step.start;
  RecoveryCode? _code;
  int _group = 0;
  double _done = 0;
  bool _busy = false;

  /// Making a new code while it is already on.
  bool _newCode = false;

  @override
  void initState() {
    super.initState();
    Vault.refresh();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _go(_Step s) => setState(() {
        _c.clear();
        _step = s;
      });

  void _makeCode({required bool replace}) {
    _newCode = replace;
    _code = RecoveryCode.create();
    _group = Random.secure().nextInt(RecoveryCode.length ~/ 4);
    _go(_Step.code);
  }

  /// Runs [work]; a problem is told in its own words.
  Future<void> _run(Future<void> Function() work, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
      if (!mounted) return;
      AppHaptics.confirm();
      if (done != null) AppToast.success(context, done);
      _code = null;
      _go(_Step.start);
    } catch (e) {
      if (!mounted) return;
      AppHaptics.warn();
      AppToast.error(context, e is VaultProblem ? e.message : "That didn't work. Please try again.");
      if (_step == _Step.working) _go(_Step.start);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmCode() async {
    final code = _code!;
    if (_newCode) {
      return _run(() => Vault.changeCode(code), done: 'Your new code works. The old one has stopped.');
    }
    _done = 0;
    _go(_Step.working);
    await _run(() => Vault.turnOn(code, progress: (p) {
          if (mounted) setState(() => _done = p);
        }), done: 'Encryption is on.');
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Vault.state,
      builder: (context, state, _) => PopScope(
        canPop: !_busy && _step == _Step.start,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !_busy) _go(_step == _Step.check ? _Step.code : _Step.start);
        },
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: SafeArea(
            child: Column(
              children: [
                EspereHeader(title: 'Encryption', onBack: () => Navigator.maybePop(context)),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                    children: switch (_step) {
                      _Step.start => switch (state) {
                          VaultState.off => _off(),
                          VaultState.open => _on(),
                          VaultState.locked => _locked(),
                          VaultState.erased => _erased(),
                        },
                      _Step.code => _showCode(),
                      _Step.check => _check(),
                      _Step.working => _working(),
                      _Step.lost => _lost(),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─── Steps ──────────────────────────────────────────────────────────

  List<Widget> _off() => [
        ..._title('Only you can read your entries',
            'Your entries are locked on this phone before they are saved. Not other people, not Espere, not anyone who opens our database can read them.'),
        _point(Icons.lock_rounded, 'Locked: entries, notes, places, budgets, savings and your own categories.'),
        _point(Icons.visibility_rounded,
            'Not locked: your name, email and photo, your currency, how many entries you have, and Split. Friends need Split to see what they owe.'),
        _point(Icons.key_rounded,
            'You get a recovery code. You need it on a new phone. If you lose the code and your phone, your entries are gone. We can\'t get them back.'),
        _point(Icons.system_update_rounded,
            'Update Espere on all your phones first. Older versions and the website can\'t show locked entries.'),
        _point(Icons.do_not_disturb_on_rounded, "Once it's on, it can't be turned off."),
        const SizedBox(height: 22),
        _button('Get my recovery code', () => _makeCode(replace: false)),
      ];

  List<Widget> _on() => [
        ..._title('Encryption is on',
            'Only your phones can read your entries, budgets and savings. Split is not locked: friends need to see it.'),
        if (Vault.unreadable > 0)
          _point(Icons.error_rounded, '${Vault.unreadable} of your entries could not be opened on this phone.'),
        _point(Icons.key_rounded,
            'Keep your recovery code safe. Without it, a new phone can\'t open your entries. Signing out also removes the key from this phone.'),
        const SizedBox(height: 22),
        _button('Get a new recovery code', () => _makeCode(replace: true)),
        const SizedBox(height: 10),
        const Text('The old code stops working after you confirm the new one.',
            style: AppText.rowSub, textAlign: TextAlign.center),
      ];

  List<Widget> _showCode() {
    final groups = _code!.toString().split('-');
    return [
      ..._title('Your recovery code',
          'Write it down, or keep it in a password manager. Don\'t keep it only on this phone. We can\'t show it again.'),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.xxl),
          boxShadow: AppShadows.card,
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 12,
          children: [
            for (var i = 0; i < groups.length; i++)
              Container(
                width: 86,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(color: KitColors.plate, borderRadius: BorderRadius.circular(14)),
                child: Column(
                  children: [
                    Text('${i + 1}', style: AppText.rowSub.copyWith(fontSize: 11)),
                    const SizedBox(height: 2),
                    Text(
                      groups[i],
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                        fontFeatures: [FontFeature.tabularFigures(), FontFeature.slashedZero()],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      const Text('There is no letter O, I, L or U in a code: a round one is always a zero.',
          style: AppText.rowSub, textAlign: TextAlign.center),
      const SizedBox(height: 18),
      _link('Copy the code', () async {
        await Clipboard.setData(ClipboardData(text: '$_code'));
        if (mounted) AppToast.success(context, 'Copied. Paste it somewhere safe.');
      }),
      const SizedBox(height: 6),
      _button('I saved it', () => _go(_Step.check)),
    ];
  }

  List<Widget> _check() {
    final right = RecoveryCode.clean(_c.text) == _code!.toString().split('-')[_group];
    return [
      ..._title('Check your copy', 'Look at the code you saved and type group ${_group + 1}.'),
      _field('Group ${_group + 1} (4 letters or numbers)', onDone: right ? _confirmCode : null),
      const SizedBox(height: 16),
      _button(_newCode ? 'Use this code' : 'Turn on encryption', right ? _confirmCode : null),
      const SizedBox(height: 4),
      _link('Show the code again', () => _go(_Step.code)),
    ];
  }

  List<Widget> _working() => [
        ..._title('Locking your entries', 'Keep Espere open and stay online. This takes a moment.'),
        const SizedBox(height: 8),
        Semantics(
          label: 'Locked so far',
          value: '${(_done * 100).round()}%',
          child: ProgressBar(value: _done, height: 10),
        ),
        const SizedBox(height: 10),
        Text('${(_done * 100).round()}% done', style: AppText.rowSub, textAlign: TextAlign.center),
      ];

  List<Widget> _locked() {
    final ready = RecoveryCode.clean(_c.text).length == RecoveryCode.length;
    void open() => _run(() => Vault.unlock(_c.text), done: 'Your entries are open on this phone.');
    return [
      ..._title('Enter your recovery code',
          'Your entries are encrypted. The code you saved when you turned this on opens them on this phone.'),
      _field('XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX', lines: 2, onDone: ready ? open : null),
      const SizedBox(height: 16),
      _button('Open my entries', ready ? open : null),
      const SizedBox(height: 4),
      _link('I lost my code', () => _go(_Step.lost)),
    ];
  }

  List<Widget> _lost() {
    final typed = _c.text.trim().toUpperCase() == 'ERASE';
    void erase() => _run(Vault.erase, done: 'You can start again now.');
    return [
      ..._title('Lost your code?', "Nobody can open your entries without it, not even us."),
      _point(Icons.phone_android_rounded,
          'Still have a phone where Espere shows your entries? Open Settings → End-to-end encryption there and get a new code.'),
      _point(Icons.delete_outline_rounded,
          'If not, you can start again with no entries. Your locked entries, budgets and savings are deleted for good. Split and friends stay.'),
      const SizedBox(height: 18),
      const Text('Type ERASE to start again', style: AppText.label),
      const SizedBox(height: 8),
      _field('ERASE', onDone: typed ? erase : null),
      const SizedBox(height: 16),
      _button('Delete my entries and start again', typed ? erase : null),
    ];
  }

  List<Widget> _erased() => [
        ..._title('Your encrypted entries were deleted',
            'The server says encryption is no longer on for your account. This happens when someone chose "I lost my code" on another phone. If that wasn\'t you, change your password now.'),
        const SizedBox(height: 14),
        _button('Start with no entries',
            () => _run(Vault.startFresh, done: 'You can start again now.')),
        const SizedBox(height: 10),
        const Text('New entries are not encrypted until you turn it on again.',
            style: AppText.rowSub, textAlign: TextAlign.center),
      ];

  // ─── Parts ──────────────────────────────────────────────────────────

  List<Widget> _title(String title, String sub) => [
        Text(title, style: AppText.screenTitle),
        const SizedBox(height: 6),
        Text(sub, style: AppText.rowSub.copyWith(fontSize: 13.5, height: 1.45)),
        const SizedBox(height: 14),
      ];

  Widget _point(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
              child: Icon(icon, size: 18, color: AppColors.dark),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(text, style: const TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.text)),
              ),
            ),
          ],
        ),
      );

  Widget _field(String hint, {int lines = 1, VoidCallback? onDone}) => TextField(
        controller: _c,
        autocorrect: false,
        enableSuggestions: false,
        minLines: 1,
        maxLines: lines,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.characters,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => onDone?.call(),
        decoration: InputDecoration(hintText: hint),
      );

  Widget _button(String label, VoidCallback? onTap) => _BigButton(label, onTap: onTap, busy: _busy);

  Widget _link(String label, VoidCallback onTap) => Center(
        child: Semantics(
          button: true,
          child: SpringPress(
            onTap: _busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      );
}

class _BigButton extends StatelessWidget {
  const _BigButton(this.label, {this.onTap, this.busy = false});
  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return Semantics(
      button: true,
      enabled: on && !busy,
      child: SpringPress(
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
                      fontSize: 15, fontWeight: FontWeight.w800, color: on ? Colors.white : AppColors.mutedLight),
                ),
        ),
      ),
    );
  }
}
