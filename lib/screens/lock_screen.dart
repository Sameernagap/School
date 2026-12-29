import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../services/biometric.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// The app locks again when it was in the background for this long.
const Duration lockAfter = Duration(minutes: 2);

/// Sits above every screen (MaterialApp.builder). When fingerprint unlock is on it covers the app
/// with [LockScreen] at start-up and when the app comes back after [lockAfter] in the background.
/// The screens underneath keep their place, so after unlocking the user is where they left off.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  final _lockKey = GlobalKey<_LockScreenState>();
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    final state = context.read<AppState>();
    if (lifecycle == AppLifecycleState.paused || lifecycle == AppLifecycleState.hidden) {
      // the fingerprint prompt itself sends the app to the background for a moment: not "leaving"
      if (!Biometric.busy) _leftAt ??= DateTime.now();
    } else if (lifecycle == AppLifecycleState.resumed) {
      final leftAt = _leftAt;
      _leftAt = null;
      if (state.locked) {
        // back from another app while locked: show the prompt again (not when the prompt just closed)
        if (!Biometric.busy) _lockKey.currentState?.prompt();
      } else if (leftAt != null && DateTime.now().difference(leftAt) >= lockAfter) {
        state.lock();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final showLock = context.select<AppState, bool>((s) => s.locked && s.status != AuthStatus.signedOut);
    return Stack(
      children: [
        // the screens underneath can't be tapped (or read by TalkBack) while locked
        ExcludeSemantics(excluding: showLock, child: AbsorbPointer(absorbing: showLock, child: widget.child)),
        if (showLock) Positioned.fill(child: LockScreen(key: _lockKey)),
      ],
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String? _message;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => prompt());
  }

  Future<void> prompt() async {
    if (_checking || !mounted) return;
    setState(() {
      _checking = true;
      _message = null;
    });
    final result = await Biometric.authenticate('Unlock the $appName app');
    if (!mounted) return;
    setState(() => _checking = false);
    switch (result) {
      case BioResult.ok:
        context.read<AppState>().unlock();
      case BioResult.cancelled:
        setState(() => _message = 'Tap the fingerprint to try again.');
      case BioResult.lockedOut:
        setState(() => _message = 'Too many tries. Wait a little, unlock your phone once, '
            'or sign in with your password.');
      case BioResult.unavailable:
        setState(() => _message = 'Fingerprint is not available on this phone right now. '
            'Sign in with your password.');
    }
  }

  Future<void> _usePassword() async {
    final state = context.read<AppState>();
    await state.logout(); // the sign-in screen opens with the login filled in
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final name = (state.user['name'] ?? '').toString();
    final school = (state.school['name'] ?? '').toString();
    return Material(
      color: AppColors.night,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            children: [
              const Spacer(flex: 2),
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(color: AppColors.sun, borderRadius: BorderRadius.circular(24)),
                child: const Icon(Icons.school_rounded, size: 42, color: AppColors.night),
              ),
              const SizedBox(height: 18),
              Text(
                school.isNotEmpty ? school : appName,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                name.isNotEmpty ? 'Welcome back, $name' : (state.savedLogin.isNotEmpty ? state.savedLogin : 'Welcome back'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFC9CCE6), fontSize: 15),
              ),
              const Spacer(flex: 2),
              Semantics(
                button: true,
                label: 'Unlock with fingerprint',
                child: InkWell(
                  onTap: _checking ? null : prompt,
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                      border: Border.all(color: AppColors.sun, width: 2),
                    ),
                    child: _checking
                        ? const Padding(
                            padding: EdgeInsets.all(38),
                            child: CircularProgressIndicator(color: AppColors.sun, strokeWidth: 3),
                          )
                        : const Icon(Icons.fingerprint_rounded, size: 64, color: AppColors.sun),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Touch to unlock',
                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              SizedBox(
                height: 44,
                child: _message == null
                    ? null
                    : Text(_message!,
                        textAlign: TextAlign.center, style: const TextStyle(color: AppColors.coral, fontSize: 13)),
              ),
              const Spacer(),
              TextButton(
                onPressed: _checking ? null : _usePassword,
                child: const Text('Sign in with password instead',
                    style: TextStyle(color: Colors.white, decoration: TextDecoration.underline)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// After a password sign-in: ask once whether to use the fingerprint next time.
Future<void> maybeOfferBiometric(BuildContext context) async {
  final state = context.read<AppState>();
  if (!state.offerBiometric) return;
  state.offerBiometric = false;
  if (!await Biometric.available()) return; // no fingerprint saved on this phone: don't ask
  await state.markBiometricAsked();
  if (!context.mounted) return;
  final yes = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: AppColors.soft(AppColors.indigo), shape: BoxShape.circle),
              child: const Icon(Icons.fingerprint_rounded, size: 44, color: AppColors.indigo),
            ),
            const SizedBox(height: 14),
            const Text('Unlock with fingerprint?',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.ink)),
            const SizedBox(height: 8),
            const Text(
              'Next time, open the app with your fingerprint or face instead of typing the password. '
              'You can change this any time in Profile.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.fingerprint_rounded),
                label: const Text('Use fingerprint'),
                onPressed: () => Navigator.pop(sheetContext, true),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: TextButton(onPressed: () => Navigator.pop(sheetContext, false), child: const Text('Not now')),
            ),
          ],
        ),
      ),
    ),
  );
  if (yes == true && context.mounted) await turnOnBiometric(context);
}

/// Checks the fingerprint once, then turns fingerprint unlock on.
Future<bool> turnOnBiometric(BuildContext context) async {
  final state = context.read<AppState>();
  if (!await Biometric.available()) {
    if (context.mounted) {
      showMessage(context, 'Add a fingerprint or face in your phone settings first.', error: true);
    }
    return false;
  }
  final result = await Biometric.authenticate('Confirm to turn on fingerprint unlock');
  if (!context.mounted) return false;
  if (result != BioResult.ok) {
    if (result == BioResult.lockedOut) showMessage(context, 'Too many tries. Try again later.', error: true);
    return false;
  }
  await state.setBiometric(true);
  if (context.mounted) showMessage(context, 'Fingerprint unlock is on.');
  return true;
}

/// Switch for the Profile screen. Hidden when the phone has no fingerprint or face, or the session is
/// not remembered on this phone.
class BiometricSwitchTile extends StatefulWidget {
  const BiometricSwitchTile({super.key});

  @override
  State<BiometricSwitchTile> createState() => _BiometricSwitchTileState();
}

class _BiometricSwitchTileState extends State<BiometricSwitchTile> {
  bool? _available;

  @override
  void initState() {
    super.initState();
    Biometric.available().then((value) {
      if (mounted) setState(() => _available = value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (!state.rememberMe || (_available != true && !state.biometricOn)) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.fingerprint_rounded, color: AppColors.indigo),
          title: const Text('Unlock with fingerprint'),
          subtitle: const Text('Open the app with your fingerprint or face'),
          value: state.biometricOn,
          onChanged: (on) async {
            if (on) {
              await turnOnBiometric(context);
            } else {
              await state.setBiometric(false);
              if (context.mounted) showMessage(context, 'Fingerprint unlock is off.');
            }
          },
        ),
        const Divider(height: 1),
      ],
    );
  }
}
