import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sketchduel_app/core/theme/app_theme.dart';
import 'package:sketchduel_app/core/widgets/busy_button.dart';
import 'package:sketchduel_app/core/widgets/page_body.dart';
import 'package:sketchduel_app/data/datasources/api_datasource.dart';
import 'package:sketchduel_app/data/repositories/auth_repository.dart';
import 'package:sketchduel_app/features/auth/validators.dart';
import 'package:sketchduel_app/features/auth/widgets/password_field.dart';

class RegisterScreen extends StatefulWidget {
  final AuthRepository? repository; // replaced in tests

  const RegisterScreen({super.key, this.repository});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  late final _repo = widget.repository ?? AuthRepository();
  final _form = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _usernameCtrl.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _register() async {
    if (_loading || !_form.currentState!.validate()) return;
    setState(() => _loading = true);
    var registered = false;
    try {
      final mustConfirm = await _repo.register(
        email: _emailCtrl.text,
        password: _passCtrl.text,
        username: _usernameCtrl.text,
      );
      registered = true;
      if (!mustConfirm) {
        await _repo.signIn(email: _emailCtrl.text, password: _passCtrl.text);
        if (mounted) context.go('/home');
        return;
      }
      if (!mounted) return;
      _showMessage('Almost there! Check your email to confirm your account.');
      context.go('/login');
    } on ApiException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
      // The account exists, only the automatic log-in failed.
      if (registered) context.go('/login');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          tooltip: 'Back to log in',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/login'),
        ),
      ),
      body: PageBody(
        center: true,
        child: Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              children: [
                const Text(
                  'Create account',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 32),
                TextFormField(
                  controller: _usernameCtrl,
                  validator: Validators.username,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.newUsername],
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    helperText: 'Other players see this name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 16),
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
                  validator: Validators.newPassword,
                  autofillHint: AutofillHints.newPassword,
                  onSubmitted: _register,
                ),
                const SizedBox(height: 32),
                BusyButton(
                  label: 'Create account',
                  busy: _loading,
                  onPressed: _register,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
