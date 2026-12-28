import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/error_banner.dart';
import '../providers/auth_provider.dart';
import '../utils/auth_validators.dart';
import '../widgets/auth_scaffold.dart';

/// Màn hình xác minh email bằng mã xác minh dùng một lần kèm bộ đếm gửi lại 60 giây.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({
    super.key,
    this.initialEmail,
  });

  final String? initialEmail;

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _tokenController = TextEditingController();
  late final TextEditingController _emailController;

  Timer? _countdownTimer;
  int _secondsRemaining = 60;

  bool get _hasInitialEmail =>
      (widget.initialEmail ?? '').trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialEmail?.trim() ?? '';
    final fallback = context.read<AuthProvider>().user?.email.trim() ?? '';
    _emailController = TextEditingController(
      text: initial.isNotEmpty ? initial : fallback,
    );
    _secondsRemaining = 60;
    _startTimer();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _tokenController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  void _startTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsRemaining <= 1) {
        timer.cancel();
        setState(() => _secondsRemaining = 0);
      } else {
        setState(() => _secondsRemaining -= 1);
      }
    });
  }

  void _startCountdown() {
    setState(() => _secondsRemaining = 60);
    _startTimer();
  }

  Future<void> _submitVerify() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final auth = context.read<AuthProvider>();
    final verified = await auth.verifyEmail(
      verificationToken: _tokenController.text.trim(),
    );
    if (!mounted || !verified) return;

    showAppSnackBar(
      context,
      'Email đã được xác minh thành công.',
      type: AppSnackBarType.success,
    );
    if (auth.isAuthenticated) {
      context.go('/home');
    } else {
      context.go('/login');
    }
  }

  Future<void> _resendCode() async {
    final auth = context.read<AuthProvider>();
    final typedEmail = _emailController.text.trim();
    final email = typedEmail.isNotEmpty
        ? typedEmail
        : (auth.user?.email.trim() ?? '');
    final emailError = validateEmail(email);
    if (emailError != null) {
      showAppSnackBar(
        context,
        'Vui lòng nhập email hợp lệ để gửi lại mã xác minh.',
        type: AppSnackBarType.warning,
      );
      return;
    }

    final message = await auth.resendVerification(email: email);
    if (!mounted || message == null) return;

    _startCountdown();
    showAppSnackBar(
      context,
      message,
      type: AppSnackBarType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final auth = context.watch<AuthProvider>();
    final effectiveEmail = widget.initialEmail?.trim().isNotEmpty == true
        ? widget.initialEmail!.trim()
        : (auth.user?.email ?? '');
    final masked = effectiveEmail.isNotEmpty ? maskEmail(effectiveEmail) : '';

    final hasKnownEmail =
        _hasInitialEmail || (auth.user?.email.trim().isNotEmpty ?? false);

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          context.read<AuthProvider>().clearError();
        }
      },
      child: AuthScaffold(
      title: 'Xác minh email',
      subtitle: 'Hoàn tất bước này để kích hoạt đầy đủ tính năng mua bán.',
      showBackButton: true,
      onBack: () {
        auth.clearError();
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/login');
        }
      },
      footer: TextButton(
        onPressed: auth.isBusy
            ? null
            : () {
                auth.clearError();
                context.go('/login');
              },
        child: const Text('Quay lại đăng nhập'),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.2),
                  ),
                ),
                child: const Icon(
                  Icons.mark_email_read_outlined,
                  size: 38,
                  color: AppColors.primary,
                  semanticLabel: 'Minh họa phong thư xác minh email',
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              masked.isNotEmpty
                  ? 'Chúng tôi đã gửi mã xác minh đến hộp thư'
                  : 'Nhập mã xác minh bạn nhận được trong hộp thư',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            if (masked.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                masked,
                textAlign: TextAlign.center,
                style: textTheme.titleSmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 20),
            if (auth.errorMessage != null) ...<Widget>[
              ErrorBanner(message: auth.errorMessage!),
              const SizedBox(height: 16),
            ],
            if (!hasKnownEmail) ...<Widget>[
              AppTextField(
                controller: _emailController,
                label: 'Email nhận mã',
                hintText: 'tenban@student.edu.vn',
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                enabled: !auth.isBusy,
                prefixIcon: const Icon(Icons.mail_outline_rounded),
              ),
              const SizedBox(height: 14),
            ],
            AppTextField(
              controller: _tokenController,
              label: 'Mã xác minh',
              hintText: 'Dán mã xác minh từ email',
              textInputAction: TextInputAction.done,
              maxLength: 256,
              showCounter: false,
              enabled: !auth.isBusy,
              prefixIcon: const Icon(Icons.verified_user_outlined),
              validator: (value) {
                final trimmed = value?.trim() ?? '';
                if (trimmed.isEmpty) {
                  return 'Vui lòng nhập mã xác minh.';
                }
                if (trimmed.length < 16) {
                  return 'Mã xác minh chưa đủ độ dài. Bạn vui lòng kiểm tra lại.';
                }
                if (trimmed.length > 256) {
                  return 'Mã xác minh vượt quá độ dài cho phép.';
                }
                return null;
              },
              onFieldSubmitted: (_) => _submitVerify(),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: auth.isBusy ? null : _submitVerify,
                child: auth.isBusy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.surface,
                          ),
                        ),
                      )
                    : const Text('Xác minh'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                onPressed: (auth.isBusy || _secondsRemaining > 0)
                    ? null
                    : _resendCode,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                  _secondsRemaining > 0
                      ? 'Gửi lại mã (${_secondsRemaining}s)'
                      : 'Gửi lại mã',
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}
