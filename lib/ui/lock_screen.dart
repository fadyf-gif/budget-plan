/// The passcode lock: the gate around the app, the lock screen and the
/// settings for turning it on and off.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/dates.dart';
import '../services/passcode.dart';
import '../services/privacy.dart';
import 'widgets.dart';

/// Makes the passcode reachable from anywhere in the app. Null when the
/// passcode is not offered.
class PasscodeScope extends InheritedNotifier<Passcode> {
  const PasscodeScope({super.key, required Passcode? passcode, required super.child})
      : super(notifier: passcode);

  static Passcode? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PasscodeScope>()?.notifier;
}

/// Shows [child], or the lock screen while locked. The app underneath keeps
/// its place, but is hidden from the screen and from screen readers.
class LockGate extends StatefulWidget {
  const LockGate({required this.passcode, required this.child, super.key});
  final Passcode passcode;
  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  Timer? _idle;
  bool _covered = false;
  bool? _hidden;

  Passcode get passcode => widget.passcode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    passcode.addListener(_changed);
    _idle = Timer.periodic(const Duration(seconds: 10), (_) => passcode.checkIdle());
    _changed();
  }

  @override
  void dispose() {
    _idle?.cancel();
    passcode.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _changed() {
    final hide = passcode.enabled;
    if (_hidden != hide) {
      _hidden = hide;
      hideFromPreviews(hide);
    }
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed;
    if (away) {
      passcode.appLeft();
    } else {
      passcode.appReturned();
    }
    // Covers the content while the system may be taking a snapshot of it.
    if (_covered != (away && passcode.enabled)) {
      setState(() => _covered = away && passcode.enabled);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = passcode.locked;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => passcode.touch(),
      onPointerMove: (_) => passcode.touch(),
      onPointerSignal: (_) => passcode.touch(),
      child: Stack(
        children: [
          ExcludeSemantics(
            excluding: locked,
            child: Offstage(offstage: locked, child: widget.child),
          ),
          if (locked) Positioned.fill(child: LockScreen(passcode: passcode)),
          if (_covered && !locked)
            const Positioned.fill(child: _PrivacyCover()),
        ],
      ),
    );
  }
}

class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: const Center(child: Icon(Icons.lock_outline, size: 48)),
      );
}

/// A number pad that also takes the keyboard's digits.
class LockScreen extends StatefulWidget {
  const LockScreen({required this.passcode, super.key});
  final Passcode passcode;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String? _message;
  bool _recovery = false;
  Timer? _tick;
  bool _busy = false;

  Passcode get passcode => widget.passcode;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && passcode.lockedOutUntil != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String? get _wait {
    final until = passcode.lockedOutUntil;
    if (until == null) return null;
    final left = until.difference(DateTime.now()).inSeconds;
    return 'Too many wrong attempts. Try again in ${left < 1 ? 1 : left} seconds.';
  }

  Future<void> _press(String digit) async {
    if (_busy || _pin.length >= 4 || passcode.lockedOutUntil != null) return;
    setState(() {
      _pin += digit;
      _message = null;
    });
    if (_pin.length < 4) return;
    _busy = true;
    // Let the fourth dot show before the check, which takes a moment.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final result = await passcode.unlock(_pin);
    _busy = false;
    if (!mounted) return;
    setState(() {
      _pin = '';
      _message = switch (result) {
        Attempt.unlocked => null,
        Attempt.wrong =>
          'Wrong passcode. ${passcode.attemptsLeft} ${passcode.attemptsLeft == 1 ? 'try' : 'tries'} left before a wait.',
        Attempt.wait => null,
      };
    });
  }

  void _back() {
    if (_pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final label = event.logicalKey.keyLabel;
    if (label.length == 1 && '0123456789'.contains(label)) {
      _press(label);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wait = _wait;
    Widget key(String label, {VoidCallback? onTap, IconData? icon, String? tip}) =>
        Padding(
          padding: const EdgeInsets.all(6),
          child: SizedBox(
            width: 72,
            height: 64,
            child: onTap == null
                ? const SizedBox.shrink()
                : OutlinedButton(
                    key: ValueKey('pin-$label'),
                    onPressed: onTap,
                    style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                    child: icon != null
                        ? Icon(icon, semanticLabel: tip)
                        : Text(label, style: const TextStyle(fontSize: 24)),
                  ),
          ),
        );
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Focus(
          autofocus: true,
          onKeyEvent: _key,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: _recovery
                  ? _RecoveryView(passcode, () => setState(() => _recovery = false))
                  : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline, size: 40, color: scheme.primary),
                  const SizedBox(height: 12),
                  Text('Financial Planner is locked',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 4),
                  const Text('Enter your 4-digit passcode'),
                  const SizedBox(height: 20),
                  Semantics(
                    label: '${_pin.length} of 4 digits entered',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 4; i++)
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _pin.length ? scheme.primary : null,
                              border: Border.all(color: scheme.primary, width: 2),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 48,
                    child: Center(
                      child: Text(wait ?? _message ?? '',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: scheme.error)),
                    ),
                  ),
                  for (final row in const [
                    ['1', '2', '3'],
                    ['4', '5', '6'],
                    ['7', '8', '9'],
                  ])
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      for (final d in row) key(d, onTap: () => _press(d)),
                    ]),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    key('', onTap: null),
                    key('0', onTap: () => _press('0')),
                    key('back',
                        onTap: _back,
                        icon: Icons.backspace_outlined,
                        tip: 'Delete last digit'),
                  ]),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => setState(() => _recovery = true),
                    child: const Text('Forgot your passcode?'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown on the lock screen itself, which sits above the app's navigator and
/// so cannot open dialogs.
class _RecoveryView extends StatefulWidget {
  const _RecoveryView(this.passcode, this.onBack);
  final Passcode passcode;
  final VoidCallback onBack;

  @override
  State<_RecoveryView> createState() => _RecoveryViewState();
}

class _RecoveryViewState extends State<_RecoveryView> {
  Passcode get p => widget.passcode;

  @override
  Widget build(BuildContext context) {
    final at = p.recoveryReadyAt;
    final hours = p.recoveryWait.inHours;
    String two(int n) => n.toString().padLeft(2, '0');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Forgot your passcode?',
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Text(at == null
              ? 'Your records are not lost. You can ask to remove the passcode, which keeps all your data. For safety it can only be removed after $hours hours, and the app stays locked until then. Entering the right passcode in the meantime cancels the request.'
              : p.recoveryReady
                  ? 'The wait is over. Removing the passcode keeps all your data and settings, and you can set a new passcode in Settings.'
                  : 'The passcode can be removed after ${niceDate(at.toLocal())} at ${two(at.toLocal().hour)}:${two(at.toLocal().minute)}. The app stays locked until then.'),
        ),
        const SizedBox(height: 16),
        if (at == null)
          FilledButton(
              onPressed: () async {
                await p.startRecovery();
                if (mounted) setState(() {});
              },
              child: const Text('Start the wait'))
        else if (p.recoveryReady)
          FilledButton(
              onPressed: p.removeAfterRecovery,
              child: const Text('Remove passcode')),
        TextButton(onPressed: widget.onBack, child: const Text('Back')),
      ],
    );
  }
}

/// A lock button for the navigation, shown only while a passcode is on.
class LockButton extends StatelessWidget {
  const LockButton({super.key});

  @override
  Widget build(BuildContext context) {
    final passcode = PasscodeScope.of(context);
    if (passcode == null || !passcode.enabled) return const SizedBox.shrink();
    return IconButton(
        tooltip: 'Lock now',
        onPressed: passcode.lock,
        icon: const Icon(Icons.lock_outline));
  }
}

/// Settings for the passcode.
class AppLockPanel extends StatelessWidget {
  const AppLockPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final passcode = PasscodeScope.of(context);
    if (passcode == null) return const SizedBox.shrink();
    return Panel(
      title: 'Passcode lock',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
              'Keeps other people out of the app on this device. It is not bank-grade protection: the data file itself is not encrypted, and 4 digits have only 10,000 combinations, so repeated mistakes are slowed down.',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          if (passcode.unavailable)
            const Text('Secure storage is not available on this device, so a passcode cannot be used.')
          else if (!passcode.enabled)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => _PinDialog(passcode, _PinMode.create)),
                  child: const Text('Turn on passcode')),
            )
          else ...[
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonal(
                  onPressed: passcode.lock, child: const Text('Lock now')),
              OutlinedButton(
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => _PinDialog(passcode, _PinMode.change)),
                  child: const Text('Change passcode')),
              OutlinedButton(
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => _PinDialog(passcode, _PinMode.remove)),
                  child: const Text('Turn off')),
            ]),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey('auto-${passcode.autoLockMinutes}'),
              initialValue: passcode.autoLockMinutes,
              decoration: const InputDecoration(
                  labelText: 'Lock after no use for'),
              items: [
                for (final m in const [1, 2, 5, 10, 15, 30])
                  DropdownMenuItem(
                      value: m, child: Text('$m ${m == 1 ? 'minute' : 'minutes'}')),
              ],
              onChanged: (m) => passcode.setAutoLock(minutes: m),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Also lock as soon as I leave the app'),
              value: passcode.lockOnLeave,
              onChanged: (v) => passcode.setAutoLock(onLeave: v),
            ),
          ],
        ],
      ),
    );
  }
}

enum _PinMode { create, change, remove }

class _PinDialog extends StatefulWidget {
  const _PinDialog(this.passcode, this.mode);
  final Passcode passcode;
  final _PinMode mode;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  Widget _box(String key, String label, TextEditingController c) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TextField(
          key: ValueKey(key),
          controller: c,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          enableSuggestions: false,
          autocorrect: false,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: label, counterText: ''),
        ),
      );

  Future<void> _submit() async {
    final p = widget.passcode;
    final mode = widget.mode;
    String? problem;
    if (mode != _PinMode.create && !isValidPin(_current.text)) {
      problem = 'Enter your current 4-digit passcode.';
    } else if (mode != _PinMode.remove) {
      if (!isValidPin(_new.text)) {
        problem = 'The new passcode must be 4 digits.';
      } else if (_new.text != _again.text) {
        problem = 'The two entries do not match.';
      }
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() => _busy = true);
    final bool ok;
    switch (mode) {
      case _PinMode.create:
        await p.enable(_new.text);
        ok = true;
      case _PinMode.change:
        ok = await p.change(_current.text, _new.text);
      case _PinMode.remove:
        ok = await p.disable(_current.text);
    }
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _error = p.lockedOutUntil != null
            ? 'Too many wrong attempts. Wait a moment and try again.'
            : 'That is not the current passcode.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.mode;
    return AlertDialog(
      title: Text(switch (mode) {
        _PinMode.create => 'Set a passcode',
        _PinMode.change => 'Change passcode',
        _PinMode.remove => 'Turn off passcode',
      }),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (mode != _PinMode.create)
              _box('pin-current', 'Current passcode', _current),
            if (mode != _PinMode.remove) ...[
              _box('pin-new', 'New 4-digit passcode', _new),
              _box('pin-again', 'Enter it again', _again),
            ],
            if (mode == _PinMode.create)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                    'If you forget it, it can be removed after a wait without losing any data.'),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(mode == _PinMode.remove ? 'Turn off' : 'Save')),
      ],
    );
  }
}
