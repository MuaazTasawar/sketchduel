import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:sketchduel_app/core/theme/app_theme.dart';
import 'package:sketchduel_app/core/widgets/busy_button.dart';
import 'package:sketchduel_app/core/widgets/page_body.dart';
import 'package:sketchduel_app/data/datasources/api_datasource.dart';
import 'package:sketchduel_app/data/repositories/auth_repository.dart';
import 'package:sketchduel_app/features/auth/validators.dart';
import 'package:sketchduel_app/features/auth/widgets/password_field.dart';

class LoginScreen extends StatefulWidget {
  final AuthRepository? repository; // replaced in tests

  const LoginScreen({super.key, this.repository});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final _repo = widget.repository ?? AuthRepository();
  final _form = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_loading || !_form.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      await _repo.signIn(email: _emailCtrl.text, password: _passCtrl.text);
      if (mounted) context.go('/home');
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageBody(
        center: true,
        child: Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              children: [
                const Text(
                  '✏️ SketchDuel',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.primaryText,
                  ),
                ).animate().fadeIn(duration: 600.ms).slideY(begin: -0.3),
                const SizedBox(height: 8),
                const Text(
                  'Same prompt. Sixty seconds. The AI decides.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 16),
                ).animate().fadeIn(delay: 200.ms),
                const SizedBox(height: 48),
                TextFormField(
                  controller: _emailCtrl,
                  validator: Validators.email,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                const SizedBox(height: 16),
                PasswordField(
                  controller: _passCtrl,
                  validator: Validators.existingPassword,
                  autofillHint: AutofillHints.password,
                  onSubmitted: _login,
                ),
                const SizedBox(height: 32),
                BusyButton(label: 'Log in', busy: _loading, onPressed: _login),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => context.go('/register'),
                  child: const Text(
                    "Don't have an account? Register",
                    style: TextStyle(color: AppTheme.primaryText),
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
