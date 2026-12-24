import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/auth_layout.dart';

/// Inject a real authentication request when a backend is available.
typedef LoginRequest = Future<void> Function(
  String identifier,
  String password,
);

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.loginRequest});
  final LoginRequest? loginRequest;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _hidden = true;
  bool _loading = false;
  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  String? _validateIdentifier(String? input) {
    final value = input?.trim() ?? '';
    if (value.isEmpty) return 'Имэйл эсвэл утасны дугаараа оруулна уу.';
    if (RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value) ||
        RegExp(r'^(\+976)?[0-9]{8}$')
            .hasMatch(value.replaceAll(RegExp(r'[\s-]'), ''))) {
      return null;
    }
    return 'Зөв имэйл эсвэл 8 оронтой утасны дугаар оруулна уу.';
  }

  Future<void> _submit() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      if (widget.loginRequest == null) {
        await AuthService.instance.login(
          _identifier.text.trim(),
          _password.text,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Туршилтын горим: бодит нэвтрэлт хийгдээгүй.'),
          ),
        );
      } else {
        await widget.loginRequest!(_identifier.text.trim(), _password.text);
      }
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Нэвтрэхэд алдаа гарлаа. Дахин оролдоно уу.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AutofillGroup(
    child: Form(
      key: _formKey,
      child: AuthLayout(
        onBack: () => Navigator.pop(context),
        photo: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: AspectRatio(
            aspectRatio: 353 / 240,
            child: Image.asset(
              'assets/images/login_interior.png',
              fit: BoxFit.cover,
              excludeFromSemantics: true,
            ),
          ),
        ),
        title: 'Тавтай морил',
        subtitle: 'Үргэлжлүүлэхийн тулд нэвтэрнэ үү.',
        fields: [
          AuthField(
            label: 'Имэйл',
            controller: _identifier,
            hint: 'name@example.com',
            validator: _validateIdentifier,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
          ),
          const SizedBox(height: 12),
          AuthField(
            label: 'Нууц үг',
            controller: _password,
            hint: '••••••••',
            obscureText: _hidden,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            validator: (value) =>
                value == null || value.isEmpty ? 'Нууц үгээ оруулна уу.' : null,
            onSubmitted: (_) => _submit(),
            suffixIcon: IconButton(
              tooltip: _hidden ? 'Нууц үг харуулах' : 'Нууц үг нуух',
              onPressed: () => setState(() => _hidden = !_hidden),
              icon: Icon(
                _hidden
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 19,
                color: authMuted,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => Navigator.pushNamed(context, '/forgot-password'),
              child: const Text('Нууц үгээ мартсан уу?'),
            ),
          ),
        ],
        submit: AuthButton(
          label: 'Нэвтрэх',
          loading: _loading,
          onPressed: _submit,
        ),
        switchLabel: 'Шинэ хэрэглэгч үү?  Бүртгүүлэх',
        onSwitch: () => Navigator.pushReplacementNamed(context, '/register'),
      ),
    ),
  );
}
