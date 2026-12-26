import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_themed.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/user_guide.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../core/services/auth_service.dart';
import '../../core/services/flip_animation.dart';
import '../../core/utils/env.dart';
import '../../widgets/page_flip_widget.dart';
import '../mushaf/mushaf_screen.dart';
import '../../core/ui/app_notice.dart';
import 'account_forms.dart';

class LoginScreen extends StatefulWidget {
  final bool fromLogout;
  const LoginScreen({super.key, this.fromLogout = false});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  static const _passwordActionsHeight = 48.0;
  bool _isLoading = false;
  bool _showOpeningAnimation = false;

  /// After a logout, the account that is leaving must not reopen the app. Once
  /// it is gone, a newly signed-in account may.
  late bool _awaitingLogout = widget.fromLogout;

  late final FlipAnimation _openFlip;

  @override
  void initState() {
    super.initState();
    _openFlip = FlipAnimation(
      vsync: this,
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeInOutCubic,
    );
  }

  Future<void> _startOpeningAnimation() async {
    setState(() => _showOpeningAnimation = true);
    final prefs = await SharedPreferences.getInstance();
    final lastPartId = prefs.getInt('lastPartId');
    await _openFlip.forward();
    if (mounted) {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          pageBuilder: (_, a1, a2) => MushafScreen(initialPartId: lastPartId),
          transitionDuration: Duration.zero,
        ),
      );
    }
  }

  Future<void> _signInWithGoogle(BuildContext context) async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final authProvider = context.read<app_auth.AuthProvider>();
      var user = await authProvider.signInWithGoogle();

      if (user != null) {
        if (mounted) await _startOpeningAnimation();
        return;
      }

      if (context.mounted) {
        var firebaseUser = FirebaseAuth.instance.currentUser;
        if (firebaseUser != null) {
          await _showRegistrationDialog(context, user: firebaseUser);
          if (authProvider.isLoggedIn && mounted) {
            await _startOpeningAnimation();
          }
        } else {
          AppNotice.show(context,
            const SnackBar(content: Text('فشل تسجيل الدخول، حاول مرة أخرى')),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        AppNotice.show(context,
          SnackBar(
            content: Text(
              AuthService.isConnectionFailure(e)
                  ? 'الاتصال بالإنترنت ضعيف أو متقطع. تحقق منه ثم حاول مرة أخرى.'
                  : 'فشل تسجيل الدخول، حاول مرة أخرى',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _signInWithLocalTestAccount({
    required String email,
    required String password,
  }) async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final user = await context
          .read<app_auth.AuthProvider>()
          .signInWithLocalTestAccount(email: email, password: password);
      if (user != null && mounted) await _startOpeningAnimation();
    } catch (error) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text('تعذر دخول حساب الاختبار: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _showRegistrationDialog(
    BuildContext context, {
    User? user,
    String? loginUsername,
    bool createPasswordAccount = false,
  }) {
    final auth = context.read<app_auth.AuthProvider>();
    return showDialog<void>(
      context: context,
      builder: (_) => AppThemed(
        child: RegistrationDialog(
          initialFullName: user?.displayName,
          loginUsername: loginUsername,
          createPasswordAccount: createPasswordAccount,
          checkUsername: (username, suggest) =>
              auth.checkUsername(username, suggest: suggest),
          register: (data) => auth.completeRegistration(
            username: data.username,
            fullName: data.fullName,
            gender: data.gender,
            isPublicAssistant: data.isPublicAssistant,
            quranicCv: data.quranicCv,
            password: data.password,
            gmail: data.gmail,
          ),
        ),
      ),
    );
  }

  Future<void> _showPasswordAccount({required bool create}) async {
    if (_isLoading) return;
    final auth = context.read<app_auth.AuthProvider>();
    // A failed logout leaves the old account signed in. Closing a dialog must
    // not reopen it; a completed sign-in or a new account may open the app.
    final leavingUid = _awaitingLogout ? auth.user?.uid : null;
    var signedIn = false;
    setState(() => _isLoading = true);
    try {
      if (create) {
        await _showRegistrationDialog(context, createPasswordAccount: true);
      } else {
        final registered = await showDialog<bool>(
          context: context,
          builder: (_) => AppThemed(
            child: PasswordLoginDialog(
              signIn: auth.signInWithPassword,
              resetPassword: auth.sendPasswordReset,
            ),
          ),
        );
        if (registered == null || !mounted) return;
        signedIn = registered;
        if (!registered) {
          await _showRegistrationDialog(
            context,
            loginUsername: auth.passwordLoginUsername,
          );
        }
      }
      if (mounted &&
          auth.isLoggedIn &&
          (signedIn || auth.user?.uid != leavingUid)) {
        await _startOpeningAnimation();
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _openFlip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ReaderSurface(child: Builder(builder: _buildCover));

  Widget _buildCover(BuildContext context) {
    return Consumer<app_auth.AuthProvider>(
      builder: (context, authProvider, _) {
        if (!authProvider.isLoggedIn) _awaitingLogout = false;
        if (authProvider.isLoggedIn && !_showOpeningAnimation && !_isLoading && !_awaitingLogout) {
          // Handle pre-existing login (app restore) — navigate directly
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted && !_showOpeningAnimation) {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const MushafScreen()),
              );
            }
          });
        }

        return Scaffold(
          body: Container(
            color: const Color(0xFF0A0F11),
            child: SafeArea(
              child: Stack(
                children: [
                  // Layer 1: the blank inside page revealed as the front cover
                  // flips open. Only soft ivory paper lives here — no duplicate
                  // artwork or subtitle. The moving front keeps its ink for the
                  // whole (unchanged) PageFlipWidget animation.
                  if (_showOpeningAnimation)
                    Center(
                      child: _buildCoverContainer(
                        context,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: _buildBlankInterior(),
                        ),
                      ),
                    ),

                  // Layer 2: The mushaf cover (with 3D rotation during animation)
                  PageFlipWidget(
                    animation: _openFlip.animation,
                    alignment: Alignment.centerRight,
                    hideChildAboveValue: 0.99,
                    child: Center(
                      child: _buildCoverContainer(
                        context,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  _buildIvoryCover(),
                                  if (!_showOpeningAnimation)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: (constraints.maxHeight * 0.055).clamp(12.0, 34.0),
                                      child: Center(
                                        child: SizedBox(
                                          width: (constraints.maxWidth * 0.76).clamp(180.0, 320.0),
                                          child: _buildLoginButtonContent(),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),

                  if (!_showOpeningAnimation)
                    Positioned(
                      left: 4, top: 0, height: 48,
                      child: TextButton.icon(
                        key: const Key('login-guide'),
                        style: TextButton.styleFrom(foregroundColor: const Color(0xFF5DCAA5)),
                        onPressed: () => openUserGuide(context),
                        icon: const Icon(Icons.menu_book_outlined),
                        label: const Text(userGuideLabel),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCoverContainer(BuildContext context, {required Widget child}) {
    final screenHeight = MediaQuery.sizeOf(context).height -
        MediaQuery.viewPaddingOf(context).vertical;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 450,
        maxHeight: (screenHeight * .72).clamp(0.0, (screenHeight - 96).clamp(0.0, double.infinity)),
      ),
      child: Container(
        key: const Key('login-cover'),
        width: double.infinity,
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0x668A6A32), width: 1),
          boxShadow: [
            BoxShadow(
              color: const Color(0x268A6A32),
              blurRadius: 14,
              spreadRadius: 0,
            ),
          ],
        ),
        child: AspectRatio(
          aspectRatio: 604 / 844,
          child: child,
        ),
      ),
    );
  }

  /// The closed book cover visual layer.
  ///
  /// Ivory paper with a subtle gradient, a thin inset muted-gold frame, a right
  /// binding/spine and narrow left page edges, the approved transparent Arabic
  /// logo (the artwork already contains "سابقون") and the exact subtitle.
  /// Deliberately contains no login controls — those are overlaid separately.
  /// Every dimension is derived from the available box so it scales from
  /// 320x568 up to large phones/tablets.
  Widget _buildIvoryCover() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final logoWidth = (w * 0.64).clamp(96.0, 330.0);
        final subtitleSize = (w * 0.036).clamp(9.0, 15.0);
        // Reserve the space the login button occupies (its height plus its
        // bottom inset and a small gap) so the art/subtitle column is laid out
        // only in the area above it. This keeps them from colliding on short
        // or landscape screens and when text is enlarged.
        final buttonInset = (h * 0.055).clamp(12.0, 34.0);
        final contentBottom = buttonInset + 52.0 + _passwordActionsHeight;

        return Stack(
          fit: StackFit.expand,
          children: [
            // Subtle warm-paper gradient (no photo, no white plate).
            Positioned.fill(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFFBF7EC),
                      Color(0xFFF4EBD6),
                      Color(0xFFEADFC4),
                    ],
                  ),
                ),
              ),
            ),
            // Frame, binding and page edges are decorative only.
            Positioned.fill(
              child: IgnorePointer(
                child: _CoverDecorations(width: w),
              ),
            ),
            // Logo + subtitle are laid out only in the area above the login
            // button. A Flexible image absorbs the remaining height so the
            // subtitle always stays visible and the art stays centred in the
            // book, even on short/landscape screens or with enlarged text.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              bottom: contentBottom,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: w * 0.8),
                  child: Column(
                    mainAxisSize: MainAxisSize.max,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Image.asset(
                          'assets/images/sabiqoon-cover-logo.png',
                          width: logoWidth,
                          fit: BoxFit.contain,
                        ),
                      ),
                      SizedBox(height: (h * 0.02).clamp(6.0, 14.0)),
                      Text(
                        'ميدان التنافس في القرآن الكريم والسنة النبوية',
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: 'Amiri',
                          fontSize: subtitleSize,
                          color: const Color(0xFF4A3C25),
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// The blank inside page shown underneath the front cover while it flips
  /// open. Soft ivory paper only — no printed artwork or subtitle — so the
  /// reveal reads as the interior of the book rather than a second cover.
  Widget _buildBlankInterior() {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFBF7EC),
            Color(0xFFF4EBD6),
            Color(0xFFEADFC4),
          ],
        ),
      ),
    );
  }

  /// Centered, accessible ivory/white Material login button placed below the
  /// cover art. Uses [ElevatedButton] so it has proper button semantics; the
  /// `_isLoading` flag disables repeat taps and swaps the label for a spinner.
  Widget _buildLoginButtonContent() {
    if (Env.useFirebaseEmulators) {
      const accounts = <(String, String, String)>[
        ('assistant-a@sabiqoon.local', 'مساعد «أ»', 'local-test-password'),
        ('student-b@sabiqoon.local', 'طالب «ب»', 'local-test-password'),
        ('student-c@sabiqoon.local', 'طالب «ج»', 'local-test-password'),
        ('competitor-n@sabiqoon.local', 'منافس «ن»', 'local-test-password'),
        ('admin@sabiqoon.local', 'مدير النظام', 'local-test-password'),
      ];
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'اختبار محلي على بيانات وهمية',
            style: TextStyle(color: Colors.white, fontFamily: 'Tajawal'),
          ),
          const SizedBox(height: 8),
          for (final account in accounts)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ElevatedButton(
                onPressed: _isLoading
                    ? null
                    : () => _signInWithLocalTestAccount(
                        email: account.$1,
                        password: account.$3,
                      ),
                child: Text(account.$2),
              ),
            ),
          _buildPasswordAccountButtons(),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [_buildGoogleSignInButton(), _buildPasswordAccountButtons()],
    );
  }

  Widget _buildPasswordAccountButtons() => SizedBox(
    height: _passwordActionsHeight,
    child: Row(
      children: [
        Expanded(child: _passwordAction(passwordLoginLabel, create: false)),
        Expanded(child: _passwordAction(passwordSignupLabel, create: true)),
      ],
    ),
  );

  Widget _passwordAction(String label, {required bool create}) => TextButton(
    onPressed: _isLoading ? null : () => _showPasswordAccount(create: create),
    child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
  );

  Widget _buildGoogleSignInButton() {
    return ElevatedButton(
      key: const Key('google-login-button'),
      onPressed: _isLoading ? null : () => _signInWithGoogle(context),
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1F1F1F),
        elevation: 2,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: const StadiumBorder(),
        side: const BorderSide(color: Color(0xFF747775)),
        minimumSize: const Size(0, 44),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: _isLoading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  color: Color(0xFF2B2B2B),
                  strokeWidth: 2.5,
                ),
              )
            : const Row(mainAxisSize: MainAxisSize.min, children: [
                CustomPaint(size: Size.square(18), painter: _GoogleLogo()),
                SizedBox(width: 8),
                Text('الدخول بحساب Google', textDirection: TextDirection.rtl,
                  style: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700, fontSize: 14)),
              ]),
      ),
    );
  }
}

/// Decorative, pointer-transparent parts of the closed cover: thin inset
/// muted-gold frame, right binding/spine and narrow left page edges. Kept in
/// its own widget so it never intercepts taps meant for the flip or the login
/// button.
class _CoverDecorations extends StatelessWidget {
  final double width;

  const _CoverDecorations({required this.width});

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xB08A6A32);
    const goldSoft = Color(0x668A6A32);
    final inset = width * 0.045;

    return Stack(
      children: [
        // Subtle page-edge shading on the left.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: width * 0.05,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Color(0x33B7A583), Color(0x00000000)],
              ),
            ),
          ),
        ),
        // A few thin page-edge lines on the left.
        ...List.generate(3, (i) {
          return Positioned(
            left: width * (0.012 + i * 0.012),
            top: inset,
            bottom: inset,
            child: Container(width: 1, color: goldSoft),
          );
        }),
        // Right-hand binding / spine.
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: width * 0.075,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Color(0x00000000),
                  Color(0x33C9B189),
                  Color(0x55A8875C),
                  Color(0x33866A3E),
                ],
              ),
            ),
          ),
        ),
        // Thin inset double frame in muted gold with a soft inner rule.
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.all(inset),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: gold, width: 1.2),
              ),
              child: Padding(
                padding: EdgeInsets.all(width * 0.012),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: goldSoft, width: 0.8),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GoogleLogo extends CustomPainter {
  const _GoogleLogo();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    void fill(int color, Path path) => canvas.drawPath(path..close(), Paint()..color = Color(color));
    fill(0xFF4285F4, Path()..moveTo(23.52,12.27)..quadraticBezierTo(23.52,11,23.3,10)
      ..lineTo(12,10)..lineTo(12,14.51)..lineTo(18.46,14.51)
      ..quadraticBezierTo(18.04,16.72,16.06,18.05)..lineTo(19.93,21.05)
      ..quadraticBezierTo(23.52,17.9,23.52,12.27));
    fill(0xFF34A853, Path()..moveTo(19.93,21.05)..quadraticBezierTo(16.8,24,12,24)
      ..cubicTo(7.3,24,3.25,21.3,1.28,17.38)..lineTo(5.3,14.26)
      ..cubicTo(6.3,17.2,8.9,19.25,12,19.25)..quadraticBezierTo(14.4,19.25,16.06,18.05));
    fill(0xFFFBBC05, Path()..moveTo(1.28,17.38)..quadraticBezierTo(-1.28,12,1.28,6.62)
      ..lineTo(5.3,9.74)..quadraticBezierTo(4.57,12,5.3,14.26));
    fill(0xFFEA4335, Path()..moveTo(1.28,6.62)..cubicTo(3.25,2.7,7.3,0,12,0)
      ..quadraticBezierTo(16.8,0,20.03,3.13)..lineTo(16.6,6.56)
      ..quadraticBezierTo(14.75,4.75,12,4.75)..cubicTo(8.9,4.75,6.3,6.8,5.3,9.74));
  }

  @override
  bool shouldRepaint(_GoogleLogo oldDelegate) => false;
}
