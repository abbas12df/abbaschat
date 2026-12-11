import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../services/admin_api_service.dart';
import '../theme/admin_theme.dart';
import '../widgets/admin_ui_kit.dart';

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _emailController = TextEditingController(
    text: AdminApiService.adminEmail,
  );
  final _passwordController = TextEditingController();
  bool _loading = false;
  bool _obscurePassword = true;
  String? _error;

  Future<void> _signIn() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final email = _emailController.text.trim();
      if (email.isEmpty || _passwordController.text.isEmpty) {
        throw Exception('يرجى إدخال البريد الإداري وكلمة المرور.');
      }
      if (email.toLowerCase() != AdminApiService.adminEmail.toLowerCase()) {
        throw Exception('الوصول مقصور حصرياً على حساب المشرف الجذري المعتمد.');
      }

      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: _passwordController.text,
      );

      if (!AdminApiService.instance.isAuthorizedAdmin(cred.user)) {
        await FirebaseAuth.instance.signOut();
        throw Exception('الحساب غير مخول أو لم يتم تأكيد ملكية البريد الإلكتروني.');
      }
    } on FirebaseAuthException catch (e) {
      String msg = 'تعذر التحقق من بيانات الاعتماد.';
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        msg = 'كلمة المرور غير صحيحة أو بيانات الاعتماد غير صالحة.';
      } else if (e.code == 'too-many-requests') {
        msg = 'تم حظر المحاولات مؤقتاً لكثرة الطلبات؛ انتظر قليلاً ثم أعد المحاولة.';
      } else if (e.message != null) {
        msg = e.message!;
      }
      setState(() => _error = msg);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AdminColors.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Subtle architectural grid + ambient radial spotlight
          CustomPaint(painter: _ArchitecturalGridPainter()),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: ObsidianCard(
                  padding: const EdgeInsets.fromLTRB(32, 34, 32, 28),
                  borderRadius: 18,
                  borderColor: AdminColors.borderStrong,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Brand Identity Row
                      Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: AdminColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: AdminColors.primaryBright.withValues(
                                  alpha: 0.35,
                                ),
                              ),
                            ),
                            child: Image.asset(
                              'assets/images/app_logo_transparent.png',
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.shield_outlined,
                                color: AdminColors.primaryBright,
                                size: 26,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'NISABA COMMAND CONSOLE',
                                  style: AdminTheme.mono(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: AdminColors.primaryBright,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'لوحة تحكم Nisaba المستقلة',
                                  style: AdminTheme.sans(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: AdminColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'بوابة الإدارة المركزية ومراقبة التشفير الطرفي — يتطلب الدخول شهادة مصادقة المشرف الجذري الموثقة.',
                        style: AdminTheme.sans(
                          fontSize: 12.5,
                          color: AdminColors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Divider(),
                      const SizedBox(height: 22),

                      Text(
                        'البريد الإداري المعتمد',
                        style: AdminTheme.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AdminColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 7),
                      TextField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        style: AdminTheme.mono(
                          fontSize: 13,
                          color: AdminColors.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'admin@domain.com',
                          prefixIcon: Icon(Icons.alternate_email_rounded, size: 18),
                        ),
                      ),
                      const SizedBox(height: 16),

                      Text(
                        'كلمة المرور',
                        style: AdminTheme.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AdminColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 7),
                      TextField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        onSubmitted: (_) => _signIn(),
                        style: AdminTheme.sans(
                          fontSize: 13.5,
                          color: AdminColors.textPrimary,
                        ),
                        decoration: InputDecoration(
                          hintText: 'أدخل كلمة مرور المشرف',
                          prefixIcon: const Icon(
                            Icons.lock_outline_rounded,
                            size: 18,
                          ),
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword
                                ? 'إظهار كلمة المرور'
                                : 'إخفاء كلمة المرور',
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                            ),
                            onPressed: () {
                              setState(
                                () => _obscurePassword = !_obscurePassword,
                              );
                            },
                          ),
                        ),
                      ),

                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AdminColors.crimson.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AdminColors.crimson.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                size: 17,
                                color: AdminColors.crimson,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: AdminTheme.sans(
                                    fontSize: 12,
                                    color: const Color(0xFFFCA5A5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 22),
                      SizedBox(
                        height: 44,
                        child: FilledButton.icon(
                          onPressed: _loading ? null : _signIn,
                          icon: _loading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.login_rounded, size: 18),
                          label: Text(
                            _loading ? 'جاري التحقق التشفيري...' : 'دخول إلى لوحة التحكم',
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          const StatusBadge(
                            label: 'Zero-Trust JWT',
                            color: AdminColors.emerald,
                            compact: true,
                          ),
                          Text(
                            'AES-256-GCM • RSA-2048',
                            style: AdminTheme.mono(
                              fontSize: 10.5,
                              color: AdminColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArchitecturalGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final spotlight = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -0.35),
        radius: 0.85,
        colors: [
          AdminColors.primary.withValues(alpha: 0.11),
          AdminColors.canvas.withValues(alpha: 0.0),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, spotlight);

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.024)
      ..strokeWidth = 1;

    const double step = 44;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
