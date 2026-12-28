import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/error_banner.dart';
import '../providers/auth_provider.dart';
import '../utils/auth_validators.dart';
import '../widgets/auth_scaffold.dart';

/// Màn hình đăng nhập tài khoản sinh viên (đăng nhập nhanh demo mặc định tắt, chỉ bật khi `DEMO_QUICK_LOGIN=true`).
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.redirectTo,
    this.demoMode,
  });

  final String? redirectTo;
  final bool? demoMode;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  bool get _isDemoMode => widget.demoMode ?? AppConfig.demoQuickLogin;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    await _performLogin(
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );
  }

  Future<void> _loginWithDemoAccount({
    required String email,
    required String password,
  }) async {
    FocusScope.of(context).unfocus();
    _emailController.text = email;
    _passwordController.text = password;
    await _performLogin(email: email, password: password);
  }

  Future<void> _performLogin({
    required String email,
    required String password,
  }) async {
    final auth = context.read<AuthProvider>();
    final success = await auth.login(email: email, password: password);
    if (!mounted) return;
    if (success) {
      showAppSnackBar(
        context,
        'Đăng nhập thành công. Chào mừng bạn quay lại!',
        type: AppSnackBarType.success,
      );
    }
  }

  void _handleGoogleSignIn() {
    if (AppConfig.googleClientId.trim().isEmpty) {
      showAppSnackBar(
        context,
        'Tính năng đăng nhập Google cần cấu hình Google Client ID trước khi sử dụng.',
        type: AppSnackBarType.warning,
      );
      return;
    }
    showAppSnackBar(
      context,
      'Vui lòng đăng nhập bằng email và mật khẩu trên phiên bản này.',
      type: AppSnackBarType.info,
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final auth = context.watch<AuthProvider>();

    return AuthScaffold(
      title: 'Chào bạn quay lại 👋',
      subtitle: 'Đăng nhập để nhắn tin, đăng bán và theo dõi giao dịch.',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                'Chưa có tài khoản?',
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              TextButton(
                onPressed: auth.isBusy
                    ? null
                    : () {
                        auth.clearError();
                        context.push('/register');
                      },
                child: const Text('Đăng ký tài khoản mới'),
              ),
            ],
          ),
          TextButton.icon(
            onPressed: auth.isBusy
                ? null
                : () {
                    auth.clearError();
                    context.go('/home');
                  },
            icon: const Icon(Icons.explore_outlined, size: 18),
            label: const Text('Xem chợ trước không cần đăng nhập'),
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
              if (auth.errorCode?.toUpperCase() == 'AUTH_EMAIL_NOT_VERIFIED')
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      final email = _emailController.text.trim();
                      final target = email.isNotEmpty
                          ? Uri(
                              path: '/verify-email',
                              queryParameters: <String, String>{'email': email},
                            ).toString()
                          : '/verify-email';
                      auth.clearError();
                      context.push(target);
                    },
                    icon: const Icon(Icons.mark_email_read_outlined, size: 18),
                    label: const Text('Xác minh email ngay'),
                  ),
                ),
              const SizedBox(height: 16),
            ],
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
              hintText: 'Nhập mật khẩu của bạn',
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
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
              validator: validateLoginPassword,
              onFieldSubmitted: (_) => _submitLogin(),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: auth.isBusy
                    ? null
                    : () {
                        auth.clearError();
                        context.push('/forgot-password');
                      },
                child: const Text('Quên mật khẩu?'),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: auth.isBusy ? null : _submitLogin,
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
                    : const Text('Đăng nhập'),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'hoặc',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: auth.isBusy ? null : _handleGoogleSignIn,
                icon: const Icon(
                  Icons.g_mobiledata_rounded,
                  size: 28,
                  color: AppColors.textPrimary,
                ),
                label: const Text('Tiếp tục với Google'),
              ),
            ),
            if (_isDemoMode) ...<Widget>[
              const SizedBox(height: 20),
              _DemoQuickLoginBox(
                isBusy: auth.isBusy,
                onSelect: _loginWithDemoAccount,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DemoQuickLoginBox extends StatelessWidget {
  const _DemoQuickLoginBox({
    required this.isBusy,
    required this.onSelect,
  });

  final bool isBusy;
  final Future<void> Function({required String email, required String password})
  onSelect;

  static const List<_DemoAccount> _accounts = <_DemoAccount>[
    _DemoAccount(
      label: 'Người mua',
      email: 'buyer.demo@student.edu.vn',
      password: 'DemoPass123',
      icon: Icons.shopping_bag_outlined,
    ),
    _DemoAccount(
      label: 'Người bán',
      email: 'seller.demo@student.edu.vn',
      password: 'DemoPass123',
      icon: Icons.storefront_outlined,
    ),
    _DemoAccount(
      label: 'Admin',
      email: 'admin.demo@student.edu.vn',
      password: 'AdminPass123',
      icon: Icons.admin_panel_settings_outlined,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primaryContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.bolt_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Đăng nhập nhanh Demo',
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Column(
            children: _accounts.map((account) {
              return Padding(
                padding: EdgeInsets.only(
                  bottom: account == _accounts.last ? 0 : 8,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        side: const BorderSide(color: AppColors.border),
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        alignment: Alignment.centerLeft,
                      ),
                      onPressed: isBusy
                          ? null
                          : () => onSelect(
                              email: account.email,
                              password: account.password,
                            ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            account.icon,
                            size: 20,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  account.label,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  account.email,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: AppColors.textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 14,
                            color: AppColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}

class _DemoAccount {
  const _DemoAccount({
    required this.label,
    required this.email,
    required this.password,
    required this.icon,
  });

  final String label;
  final String email;
  final String password;
  final IconData icon;
}
