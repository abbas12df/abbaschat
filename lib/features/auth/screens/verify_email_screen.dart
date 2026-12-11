import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'auth_wrapper.dart';
import '../services/auth_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/nisaba_button.dart';

class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen>
    with WidgetsBindingObserver {
  Timer? _countdownTimer;
  Timer? _pollingTimer;
  bool _canResend = false;
  int _secondsRemaining = 60;
  bool _isChecking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTimer();
    _startPolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // When the user returns from their email client or browser, check immediately
    if (state == AppLifecycleState.resumed) {
      _checkEmailVerified();
    }
  }

  void _startTimer() {
    _countdownTimer?.cancel();
    setState(() {
      _canResend = false;
      _secondsRemaining = 60;
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining > 0) {
        if (mounted) setState(() => _secondsRemaining--);
      } else {
        if (mounted) setState(() => _canResend = true);
        timer.cancel();
      }
    });
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _checkEmailVerified();
    });
  }

  Future<void> _checkEmailVerified() async {
    if (_isChecking) return;
    _isChecking = true;

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        // Critical: Force reload of user account state from Firebase servers
        await user.reload();

        // Must re-read currentUser because User instances in FlutterFire are immutable
        final refreshedUser = FirebaseAuth.instance.currentUser;
        if (refreshedUser != null && refreshedUser.emailVerified) {
          _pollingTimer?.cancel();
          _countdownTimer?.cancel();

          // Invalidate authStateProvider so Riverpod emits the updated User object immediately
          ref.invalidate(authStateProvider);

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('تم تأكيد البريد بنجاح! جاري الدخول... ✅'),
                backgroundColor: Colors.green,
              ),
            );

            // Restart app flow to enter CompleteProfileScreen or HomeScreen
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const AuthWrapper()),
              (route) => false,
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Email verification check error: $e');
    } finally {
      _isChecking = false;
    }
  }

  Future<void> _resendEmail() async {
    if (!_canResend) return;
    try {
      await ref.read(authServiceProvider).sendEmailVerification();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إرسال الرابط مجدداً ✅')),
        );
      }
      _startTimer();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ: $e')),
        );
      }
    }
  }

  Future<void> _signOutAndReturn() async {
    _pollingTimer?.cancel();
    _countdownTimer?.cancel();
    await ref.read(authServiceProvider).signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthWrapper()),
        (route) => false,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _pollingTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final email = FirebaseAuth.instance.currentUser?.email ?? "";

    return Scaffold(
      appBar: AppBar(
        title: const Text('تأكيد البريد الإلكتروني'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'العودة لتسجيل الدخول',
          onPressed: _signOutAndReturn,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'تسجيل الخروج',
            onPressed: _signOutAndReturn,
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                    Icons.mark_email_unread_outlined,
                    size: 100,
                    color: Colors.amber,
                  )
                  .animate()
                  .scale(duration: 800.ms, curve: Curves.easeOutCubic),
              const SizedBox(height: 32),

              const Text(
                'تحقق من بريدك الوارد',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),

              Text(
                'لقد أرسلنا رابط تفعيل إلى:\n$email\n\nيرجى الضغط على الرابط في الرسالة لتفعيل حسابك، وسيتم نقلك تلقائياً فور التأكيد.',
                textAlign: TextAlign.center,
                style: const TextStyle(height: 1.5, color: Colors.grey),
              ),

              const SizedBox(height: 40),

              NisabaButton(
                onPressed: _canResend ? _resendEmail : () {},
                icon: Icons.refresh,
                text: _canResend
                    ? 'إعادة إرسال الرابط'
                    : 'انتظر $_secondsRemaining ثانية لإعادة الإرسال',
              ),

              const SizedBox(height: 14),

              NisabaButton(
                onPressed: () => _checkEmailVerified(),
                type: NisabaButtonType.text,
                text: 'لقد قمت بالتفعيل، تحديث الآن 🔄',
              ),

              const SizedBox(height: 24),

              const Divider(),

              const SizedBox(height: 16),

              NisabaButton(
                onPressed: _signOutAndReturn,
                type: NisabaButtonType.secondary,
                icon: Icons.login_rounded,
                text: 'تسجيل الدخول بحساب موجود',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
