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
import '../widgets/password_strength_meter.dart';

/// Màn hình đăng ký tài khoản sinh viên mới kèm thanh đo độ mạnh mật khẩu.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String _currentPassword = '';

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submitRegister() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final auth = context.read<AuthProvider>();
    final email = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text;

    final result = await auth.register(
      displayName: _nameController.text.trim(),
      email: email,
      password: password,
      passwordConfirmation: _confirmPasswordController.text,
    );

    if (!mounted || result == null) return;

    if (result.verificationRequired) {
      showAppSnackBar(
        context,
        'Đăng ký thành công! Vui lòng xác minh email của bạn.',
        type: AppSnackBarType.success,
      );
      context.go(
        Uri(
          path: '/verify-email',
          queryParameters: <String, String>{'email': email},
        ).toString(),
      );
      return;
    }

    final loggedIn = await auth.login(email: email, password: password);
    if (!mounted) return;
    if (loggedIn) {
      showAppSnackBar(
        context,
        'Chào mừng bạn đến với Chợ Đồ Cũ Sinh Viên!',
        type: AppSnackBarType.success,
      );
    } else {
      auth.clearError();
      showAppSnackBar(
        context,
        'Đăng ký thành công. Bạn có thể đăng nhập ngay bây giờ.',
        type: AppSnackBarType.success,
      );
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final auth = context.watch<AuthProvider>();

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          context.read<AuthProvider>().clearError();
        }
      },
      child: AuthScaffold(
      title: 'Tạo tài khoản mới',
      subtitle: 'Tham gia cộng đồng trao đổi đồ dùng học tập an toàn.',
      showBackButton: true,
      onBack: () {
        auth.clearError();
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/login');
        }
      },
      footer: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            'Đã có tài khoản?',
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          TextButton(
            onPressed: auth.isBusy
                ? null
                : () {
                    auth.clearError();
                    context.go('/login');
                  },
            child: const Text('Đăng nhập'),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (auth.errorMessage != null) ...<Widget>[
              ErrorBanner(message: auth.errorMessage!),
              const SizedBox(height: 16),
            ],
            AppTextField(
              controller: _nameController,
              label: 'Tên hiển thị',
              hintText: 'Ví dụ: Nguyễn Minh Anh',
              textInputAction: TextInputAction.next,
              maxLength: 50,
              showCounter: false,
              enabled: !auth.isBusy,
              prefixIcon: const Icon(Icons.person_outline_rounded),
              validator: validateDisplayName,
            ),
            const SizedBox(height: 14),
            AppTextField(
              controller: _emailController,
              label: 'Email',
              hintText: 'tenban@student.edu.vn',
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              enabled: !auth.isBusy,
              prefixIcon: const Icon(Icons.mail_outline_rounded),
              validator: validateEmail,
            ),
            const SizedBox(height: 14),
            AppTextField(
              controller: _passwordController,
              label: 'Mật khẩu',
              hintText: 'Ít nhất 8 ký tự, gồm chữ và số',
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.next,
              enabled: !auth.isBusy,
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
              onChanged: (value) => setState(() => _currentPassword = value),
              validator: validateNewPassword,
            ),
            const SizedBox(height: 10),
            PasswordStrengthMeter(password: _currentPassword),
            const SizedBox(height: 14),
            AppTextField(
              controller: _confirmPasswordController,
              label: 'Xác nhận mật khẩu',
              hintText: 'Nhập lại mật khẩu',
              obscureText: _obscureConfirmPassword,
              textInputAction: TextInputAction.done,
              enabled: !auth.isBusy,
              prefixIcon: const Icon(Icons.lock_reset_rounded),
              suffixIcon: IconButton(
                tooltip: _obscureConfirmPassword
                    ? 'Hiện mật khẩu xác nhận'
                    : 'Ẩn mật khẩu xác nhận',
                onPressed: () => setState(
                  () => _obscureConfirmPassword = !_obscureConfirmPassword,
                ),
                icon: Icon(
                  _obscureConfirmPassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Vui lòng nhập lại mật khẩu.';
                }
                if (value != _passwordController.text) {
                  return 'Mật khẩu xác nhận không khớp.';
                }
                return null;
              },
              onFieldSubmitted: (_) => _submitRegister(),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: auth.isBusy ? null : _submitRegister,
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
                    : const Text('Đăng ký'),
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}
