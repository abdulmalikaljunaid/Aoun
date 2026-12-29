import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quran_connect/features/auth/services/auth_service.dart';
import 'package:quran_connect/core/services/auth_cache_service.dart';
import 'package:quran_connect/core/supa_config.dart';
import 'package:quran_connect/core/services/background_service.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:quran_connect/core/design_system/design_system.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _isGoogleLoading = false;
  bool _isLogin = true;
  late final StreamSubscription<AuthState> _authSubscription;
  bool _redirecting = false;

  @override
  void initState() {
    super.initState();
    // Listen to auth state changes — critical for OAuth callback handling
    // When Google Sign-In redirects back, supabase_flutter fires signedIn event
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen(
      (data) async {
        if (_redirecting) return;
        final session = data.session;
        final event = data.event;

        debugPrint('LoginScreen auth event: $event, session: ${session != null}');

        if (event == AuthChangeEvent.signedIn && session != null) {
          _redirecting = true;

          // Cache user session
          final authCache = AuthCacheService();
          await authCache.cacheUserSession(
            session.user.id,
            session.user.email ?? '',
          );
          await authCache.disableGuestMode();

          // Register background task
          try {
            await BackgroundService.registerPeriodicTask(
              SupaConfig.url,
              SupaConfig.anonKey,
            );
          } catch (_) {}

          if (mounted) {
            HapticFeedback.mediumImpact();
            context.go('/home');
          }
        }
      },
      onError: (error) {
        debugPrint('LoginScreen auth stream error: $error');
      },
    );
  }

  @override
  void dispose() {
    _authSubscription.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _isLoading = true);
    final authService = ref.read(authServiceProvider);
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    try {
      if (_isLogin) {
        final response = await authService.signIn(email, password);
        // The central onAuthStateChange listener (in AuthBootstrapService
        // and the one in initState) will also fire signedIn and navigate,
        // but we explicitly navigate here so the user isn't left on the
        // login screen on the rare path where the event arrives late.
        if (response.user != null && mounted && !_redirecting) {
          _redirecting = true;
          if (mounted) {
            HapticFeedback.mediumImpact();
            context.go('/home');
          }
        }
      } else {
        await authService.signUp(email, password);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم إنشاء الحساب بنجاح! يرجى التحقق من بريدك الإلكتروني والنقر على رابط التفعيل.'),
              duration: Duration(seconds: 5),
            ),
          );
          setState(() => _isLogin = true);
        }
      }
    } on AuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        String errorMessage = 'حدث خطأ غير متوقع';
        if (e.toString().contains('network') ||
            e.toString().contains('connection')) {
          errorMessage = 'تحقق من اتصالك بالإنترنت';
        } else if (e.toString().contains('timeout')) {
          errorMessage = 'انتهت مهلة الاتصال. يرجى المحاولة مرة أخرى';
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage),
            backgroundColor: Theme.of(context).colorScheme.error,
            action: SnackBarAction(
              label: 'إعادة المحاولة',
              textColor: Colors.white,
              onPressed: () => _submit(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _continueAsGuest() async {
    setState(() => _isLoading = true);
    try {
      final authService = ref.read(authServiceProvider);

      // Enable guest mode
      await authService.enableGuestMode();

      // Navigate to home
      if (mounted) {
        context.go('/home');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('حدث خطأ: ${e.toString()}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _signInWithGoogle() async {
    if (_isGoogleLoading || _isLoading) return;
    
    // Haptic feedback for better UX
    if (!kIsWeb) HapticFeedback.lightImpact();
    
    setState(() => _isGoogleLoading = true);
    final authService = ref.read(authServiceProvider);

    try {
      await authService.signInWithGoogle();
      // OAuth flow launched — browser/custom tab opened
      // The auth state listener in initState will handle navigation
      // when the user returns with a valid session
      
      // Reset loading after a delay (user may have cancelled in browser)
      // If auth succeeds, _redirecting will be true and we navigate away
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted && !_redirecting) {
          setState(() => _isGoogleLoading = false);
        }
      });
    } catch (e) {
      if (mounted) {
        String errorMessage = e.toString();
        
        // Remove "Exception: " prefix if present
        if (errorMessage.startsWith('Exception: ')) {
          errorMessage = errorMessage.substring(11);
        }
        if (errorMessage.contains('sign_in_failed') ||
            errorMessage.contains('ApiException: 10') ||
            errorMessage.contains('10:')) {
          errorMessage =
              'تعذر إكمال تسجيل الدخول عبر Google حالياً. تأكد من الاتصال بالإنترنت أو جرّب الدخول بالبريد الإلكتروني.';
        }

        if (!kIsWeb) HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage),
            backgroundColor: Theme.of(context).colorScheme.error,
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'إعادة المحاولة',
              textColor: Colors.white,
              onPressed: () => _signInWithGoogle(),
            ),
          ),
        );
        setState(() => _isGoogleLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final busy = _isLoading || _isGoogleLoading;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Hero branding
                Container(
                  width: 88,
                  height: 88,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: theme.brightness == Brightness.dark
                        ? AppColors.heroGradientDark
                        : AppColors.heroGradient,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: colorScheme.primary.withValues(alpha: 0.3),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.menu_book_rounded,
                    color: Colors.white,
                    size: 40,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'عون',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.displayMedium?.copyWith(
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'رفيقك في القرآن والذكر',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.xl),

                // Google Sign-In Button - Prominent position at the top
                _buildGoogleSignInButton(context),

                const SizedBox(height: AppSpacing.lg),

                // Divider with "أو"
                Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      child: Text('أو', style: theme.textTheme.bodySmall),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),

                const SizedBox(height: AppSpacing.lg),

                AppTextField(
                  controller: _emailController,
                  label: 'البريد الإلكتروني',
                  prefixIcon: Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  enabled: !busy,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _passwordController,
                  label: 'كلمة المرور',
                  prefixIcon: Icons.lock_outline,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => busy ? null : _submit(),
                  enabled: !busy,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: _isLogin ? 'تسجيل الدخول' : 'إنشاء حساب',
                  isLoading: _isLoading,
                  onPressed: busy ? null : _submit,
                  expanded: true,
                ),
                const SizedBox(height: AppSpacing.md),
                AppButton(
                  label: _isLogin
                      ? 'ليس لديك حساب؟ سجل الآن'
                      : 'لديك حساب بالفعل؟ سجل الدخول',
                  variant: AppButtonVariant.text,
                  onPressed:
                      busy ? null : () => setState(() => _isLogin = !_isLogin),
                ),

                const SizedBox(height: AppSpacing.md),
                // Continue as Guest button
                AppButton(
                  label: 'المتابعة كزائر',
                  icon: Icons.person_outline,
                  variant: AppButtonVariant.outlined,
                  onPressed: busy ? null : _continueAsGuest,
                  expanded: true,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'يمكنك استخدام التطبيق بدون حساب، لكن بعض الميزات ستكون محدودة',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGoogleSignInButton(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final onSurface = colorScheme.onSurface;

    return Container(
      decoration: BoxDecoration(
        borderRadius: AppRadius.mdAll,
        border: Border.all(
          color: onSurface.withValues(alpha: 0.15),
          width: 1.5,
        ),
        color: colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.3 : 0.08,
            ),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: (_isLoading || _isGoogleLoading) ? null : _signInWithGoogle,
          borderRadius: AppRadius.mdAll,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isGoogleLoading) ...[
                  SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ] else ...[
                  SvgPicture.asset(
                    'assets/images/google_logo.svg',
                    height: 24,
                    width: 24,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(width: 12),
                ],
                Flexible(
                  child: Text(
                    _isGoogleLoading
                        ? 'جاري تسجيل الدخول...'
                        : 'المتابعة باستخدام Google',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
