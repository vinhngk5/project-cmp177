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

/// Màn hình khôi phục mật khẩu 2 bước: gửi yêu cầu qua email và đặt lại mật khẩu mới.
class ForgotResetPasswordScreen extends StatefulWidget {
  const ForgotResetPasswordScreen({super.key});

  @override
  State<ForgotResetPasswordScreen> createState() =>
      _ForgotResetPasswordScreenState();
}

class _ForgotResetPasswordScreenState extends State<ForgotResetPasswordScreen> {
  final _emailFormKey = GlobalKey<FormState>();
  final _resetFormKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();
  final _tokenController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  int _step = 0;
  String? _neutralNotice;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String _currentNewPassword = '';

  @override
  void dispose() {
    _emailController.dispose();
    _tokenController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _requestResetCode() async {
    FocusScope.of(context).unfocus();
    if (!(_emailFormKey.currentState?.validate() ?? false)) return;

    final auth = context.read<AuthProvider>();
    final message = await auth.forgotPassword(
      email: _emailController.text.trim(),
    );
    if (!mounted || message == null) return;

    setState(() {
      _neutralNotice = message;
      _step = 1;
    });
  }

  Future<void> _submitResetPassword() async {
    FocusScope.of(context).unfocus();
    if (!(_resetFormKey.currentState?.validate() ?? false)) return;

    final auth = context.read<AuthProvider>();
    final ok = await auth.resetPassword(
      resetToken: _tokenController.text.trim(),
      newPassword: _newPasswordController.text,
      passwordConfirmation: _confirmPasswordController.text,
    );
    if (!mounted || !ok) return;

    showAppSnackBar(
      context,
      'Đặt lại mật khẩu thành công. Vui lòng đăng nhập lại.',
      type: AppSnackBarType.success,
    );
    context.go('/login');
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
      title: _step == 0 ? 'Quên mật khẩu' : 'Đặt lại mật khẩu',
      subtitle: _step == 0
          ? 'Nhập email đã đăng ký để nhận mã đặt lại mật khẩu.'
          : 'Nhập mã xác nhận từ email và chọn mật khẩu mới.',
      showBackButton: true,
      onBack: () {
        auth.clearError();
        if (_step == 1) {
          setState(() => _step = 0);
        } else if (context.canPop()) {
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _StepIndicator(currentStep: _step),
          const SizedBox(height: 18),
          if (auth.errorMessage != null) ...<Widget>[
            ErrorBanner(message: auth.errorMessage!),
            const SizedBox(height: 16),
          ],
          if (_step == 0)
            Form(
              key: _emailFormKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AppTextField(
                    controller: _emailController,
                    label: 'Email đăng ký',
                    hintText: 'tenban@student.edu.vn',
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.done,
                    enabled: !auth.isBusy,
                    prefixIcon: const Icon(Icons.mail_outline_rounded),
                    validator: validateEmail,
                    onFieldSubmitted: (_) => _requestResetCode(),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: auth.isBusy ? null : _requestResetCode,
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
                          : const Text('Gửi mã đặt lại'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: auth.isBusy
                        ? null
                        : () {
                            auth.clearError();
                            setState(() => _step = 1);
                          },
                    child: const Text('Tôi đã có mã đặt lại mật khẩu'),
                  ),
                ],
              ),
            )
          else
            Form(
              key: _resetFormKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (_neutralNotice != null) ...<Widget>[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.infoContainer,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.info.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Icon(
                            Icons.info_outline_rounded,
                            color: AppColors.info,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _neutralNotice!,
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.info,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  AppTextField(
                    controller: _tokenController,
                    label: 'Mã đặt lại mật khẩu',
                    hintText: 'Dán mã nhận được từ email',
                    textInputAction: TextInputAction.next,
                    enabled: !auth.isBusy,
                    prefixIcon: const Icon(Icons.key_outlined),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Vui lòng nhập mã đặt lại mật khẩu.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  AppTextField(
                    controller: _newPasswordController,
                    label: 'Mật khẩu mới',
                    hintText: 'Ít nhất 8 ký tự, gồm chữ và số',
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.next,
                    enabled: !auth.isBusy,
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword
                          ? 'Hiện mật khẩu'
                          : 'Ẩn mật khẩu',
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                    onChanged: (value) =>
                        setState(() => _currentNewPassword = value),
                    validator: validateNewPassword,
                  ),
                  const SizedBox(height: 10),
                  PasswordStrengthMeter(password: _currentNewPassword),
                  const SizedBox(height: 14),
                  AppTextField(
                    controller: _confirmPasswordController,
                    label: 'Xác nhận mật khẩu mới',
                    hintText: 'Nhập lại mật khẩu mới',
                    obscureText: _obscureConfirmPassword,
                    textInputAction: TextInputAction.done,
                    enabled: !auth.isBusy,
                    prefixIcon: const Icon(Icons.lock_reset_rounded),
                    suffixIcon: IconButton(
                      tooltip: _obscureConfirmPassword
                          ? 'Hiện mật khẩu xác nhận'
                          : 'Ẩn mật khẩu xác nhận',
                      onPressed: () => setState(
                        () =>
                            _obscureConfirmPassword = !_obscureConfirmPassword,
                      ),
                      icon: Icon(
                        _obscureConfirmPassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Vui lòng nhập lại mật khẩu mới.';
                      }
                      if (value != _newPasswordController.text) {
                        return 'Mật khẩu xác nhận không khớp.';
                      }
                      return null;
                    },
                    onFieldSubmitted: (_) => _submitResetPassword(),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: auth.isBusy ? null : _submitResetPassword,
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
                          : const Text('Đặt lại mật khẩu'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: auth.isBusy
                        ? null
                        : () {
                            auth.clearError();
                            setState(() => _step = 0);
                          },
                    child: const Text('Gửi lại mã cho email khác'),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
    );
  }
}

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({required this.currentStep});

  final int currentStep;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: <Widget>[
        Flexible(
          child: _StepBadge(
            index: 1,
            label: 'Nhập email',
            active: currentStep == 0,
            completed: currentStep > 0,
            textTheme: textTheme,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 2,
            color: currentStep > 0 ? AppColors.primary : AppColors.border,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: _StepBadge(
            index: 2,
            label: 'Đặt lại',
            active: currentStep == 1,
            completed: false,
            textTheme: textTheme,
          ),
        ),
      ],
    );
  }
}

class _StepBadge extends StatelessWidget {
  const _StepBadge({
    required this.index,
    required this.label,
    required this.active,
    required this.completed,
    required this.textTheme,
  });

  final int index;
  final String label;
  final bool active;
  final bool completed;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final highlighted = active || completed;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: highlighted ? AppColors.primary : AppColors.skeleton,
            shape: BoxShape.circle,
          ),
          child: completed
              ? const Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: AppColors.surface,
                )
              : Text(
                  '$index',
                  style: textTheme.labelSmall?.copyWith(
                    color: highlighted
                        ? AppColors.surface
                        : AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelMedium?.copyWith(
              color: highlighted
                  ? AppColors.textPrimary
                  : AppColors.textSecondary,
              fontWeight: highlighted ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
