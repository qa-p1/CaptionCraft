import 'dart:async';

import 'package:flutter/material.dart';
import 'core/utils/app_preferences.dart';
import 'core/constants/app_mode_constants.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/firebase_service.dart';
import 'core/utils/api_key_vault.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/home/screens/home_screen.dart';
import 'features/auth/providers/auth_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'shared/widgets/app_surface.dart';
import 'shared/widgets/captioncraft_brand.dart';

enum CaptionCraftLaunchMode { cloud, localDesktop, startupFailure }

class CaptionCraftApp extends ConsumerWidget {
  const CaptionCraftApp({
    super.key,
    this.launchMode = CaptionCraftLaunchMode.cloud,
  });

  final CaptionCraftLaunchMode launchMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (launchMode == CaptionCraftLaunchMode.startupFailure) {
      return _app(const _AppStartupErrorScreen());
    }
    if (launchMode == CaptionCraftLaunchMode.localDesktop) {
      return _app(const _LocalHome());
    }

    final authState = ref.watch(authStateProvider);
    final guestMode = ref.watch(guestModeProvider);
    // Signing in ends guest mode, so a later sign-out returns to the sign-in
    // screen instead of silently reopening the on-device library.
    ref.listen(authStateProvider, (_, next) {
      if (next.valueOrNull != null && ref.read(guestModeProvider) == true) {
        unawaited(ref.read(guestModeProvider.notifier).set(false));
      }
    });

    Widget signedOut() {
      if (guestMode == null) return const _AppBootScreen();
      if (guestMode) {
        return const _LocalHome(key: ValueKey('guest-home'), guest: true);
      }
      ApiKeys.selectOwner(null);
      return const LoginScreen();
    }

    return _app(
      authState.when(
        data: (user) {
          if (user == null) return signedOut();
          ApiKeys.selectOwner(user.uid);
          return HomeScreen(key: ValueKey(user.uid));
        },
        loading: () => const _AppBootScreen(),
        error: (error, _) {
          // A transient auth-stream failure is not a sign-out event. Keep an
          // already restored Firebase session usable; otherwise offer retry.
          if (FirebaseService.currentUser != null) {
            final uid = FirebaseService.currentUser!.uid;
            ApiKeys.selectOwner(uid);
            return HomeScreen(key: ValueKey(uid));
          }
          if (guestMode == true) {
            return const _LocalHome(key: ValueKey('guest-home'), guest: true);
          }
          return _AppAuthErrorScreen(
            message: error.toString(),
            onRetry: () => ref.invalidate(authStateProvider),
          );
        },
      ),
    );
  }

  static Widget _app(Widget home) => MaterialApp(
    title: 'CaptionCraft',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.darkTheme,
    home: home,
  );
}

/// The on-device library used by Windows builds, guests who skipped sign-in,
/// and anyone continuing offline after account services failed to start.
class _LocalHome extends StatelessWidget {
  const _LocalHome({super.key, this.guest = false});

  final bool guest;

  @override
  Widget build(BuildContext context) {
    ApiKeys.selectOwner(localDesktopOwnerUid, cloud: false);
    return HomeScreen(localOwnerUid: localDesktopOwnerUid, isGuest: guest);
  }
}

class _AppStartupErrorScreen extends StatelessWidget {
  const _AppStartupErrorScreen();

  @override
  Widget build(BuildContext context) {
    void continueOffline() => Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const _LocalHome()),
    );
    return Scaffold(
      backgroundColor: kBackground,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: AppPanel(
                elevated: true,
                padding: EdgeInsets.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: CaptionCraftMark(size: 42, radius: 11),
                    ),
                    AppEmptyState(
                      icon: Icons.cloud_off_rounded,
                      title: 'Account services are unavailable',
                      message:
                          'Sign-in and cloud backup could not start. You can keep editing on this device; projects stay here until account services work again.',
                      action: FilledButton.icon(
                        key: const ValueKey('startup_continue_offline'),
                        onPressed: continueOffline,
                        icon: const Icon(Icons.edit_note_rounded, size: 18),
                        label: const Text('Continue offline'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppAuthErrorScreen extends StatelessWidget {
  const _AppAuthErrorScreen({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: AppPanel(
                elevated: true,
                padding: EdgeInsets.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: CaptionCraftMark(size: 42, radius: 11),
                    ),
                    AppEmptyState(
                      icon: Icons.cloud_off_rounded,
                      title: 'Could not restore your session',
                      message: message.replaceFirst('Exception: ', ''),
                      action: FilledButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Try again'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppBootScreen extends StatelessWidget {
  const _AppBootScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      body: Stack(
        children: [
          const Positioned.fill(
            child: CustomPaint(painter: _BootTimelinePainter()),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    boxShadow: [
                      BoxShadow(color: Color(0x33FF7548), blurRadius: 28),
                    ],
                  ),
                  child: CaptionCraftMark(size: 62, radius: 17),
                ),
                const SizedBox(height: 20),
                const Text(
                  'CaptionCraft',
                  style: TextStyle(
                    color: kTextPrimary,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  'OPENING YOUR CUT',
                  style: TextStyle(
                    color: kTextSecondary,
                    fontFamily: kMonoFontFamily,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.45,
                  ),
                ),
                const SizedBox(height: 24),
                const SizedBox(
                  width: 88,
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    borderRadius: BorderRadius.all(Radius.circular(999)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BootTimelinePainter extends CustomPainter {
  const _BootTimelinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = kBorder.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    final centerY = size.height * 0.72;
    canvas.drawLine(Offset(0, centerY), Offset(size.width, centerY), line);
    for (var x = 0.0; x < size.width; x += 44) {
      canvas.drawLine(Offset(x, centerY - 10), Offset(x, centerY + 10), line);
    }
    final playhead = Paint()
      ..color = kAccent.withValues(alpha: 0.55)
      ..strokeWidth = 1.5;
    canvas.drawLine(
      Offset(size.width * 0.5, centerY - 30),
      Offset(size.width * 0.5, centerY + 30),
      playhead,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
