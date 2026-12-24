import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/auth_layout.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _hidden = true, _accepted = false, _loading = false, _termsError = false;
  @override
  void dispose() {
    _name.dispose();
    _identifier.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final valid = _form.currentState!.validate();
    setState(() => _termsError = !_accepted);
    if (!valid || !_accepted) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      await AuthService.instance.register(
        _name.text,
        _identifier.text,
        _password.text,
      );
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Туршилтын горим: бодит бүртгэл үүсээгүй.'),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Алдаа гарлаа. Дахин оролдоно уу.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AutofillGroup(
    child: Form(
      key: _form,
      child: AuthLayout(
        onBack: () => Navigator.popUntil(context, (r) => r.isFirst),
        title: 'Бүртгэл үүсгэх',
        subtitle: 'Гэрийн санаагаа нэг дор хадгалаарай.',
        fields: [
          AuthField(
            label: 'Нэр',
            controller: _name,
            hint: 'Таны нэр',
            autofillHints: const [AutofillHints.name],
            validator: (v) => (v?.trim().runes.length ?? 0) < 2
                ? 'Нэрээ 2-оос доошгүй тэмдэгтээр оруулна уу.'
                : null,
          ),
          const SizedBox(height: 12),
          AuthField(
            label: 'Имэйл',
            controller: _identifier,
            hint: 'name@example.com',
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
            validator: (v) {
              final value = v?.trim() ?? '';
              return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value) ||
                      RegExp(r'^(\+976)?[0-9]{8}$')
                          .hasMatch(value.replaceAll(RegExp(r'[\s-]'), ''))
                  ? null
                  : 'Зөв имэйл эсвэл 8 оронтой утасны дугаар оруулна уу.';
            },
          ),
          const SizedBox(height: 12),
          AuthField(
            label: 'Нууц үг',
            controller: _password,
            hint: '••••••••',
            obscureText: _hidden,
            autofillHints: const [AutofillHints.newPassword],
            validator: (v) {
              final value = v ?? '';
              return value.length >= 8 &&
                      RegExp(r'[A-ZА-ЯӨҮЁ]').hasMatch(value) &&
                      RegExp(r'[a-zа-яөүё]').hasMatch(value) &&
                      RegExp(r'[0-9]').hasMatch(value)
                  ? null
                  : '8-аас доошгүй тэмдэгт, том жижиг үсэг, тоо оруулна уу.';
            },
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

          const SizedBox(height: 12),
          AuthField(
            label: 'Нууц үг давтах',
            controller: _confirmation,
            hint: '••••••••',
            obscureText: _hidden,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            validator: (value) =>
                value != _password.text ? 'Нууц үг таарахгүй байна.' : null,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Transform.scale(
                scale: 0.75,
                child: Checkbox(
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  value: _accepted,
                  activeColor: Colors.black54,
                  onChanged: _loading
                      ? null
                      : (v) => setState(() {
                          _accepted = v!;
                          _termsError = !v;
                        }),
                ),
              ),
              const Expanded(
                child: Text(
                  'Үйлчилгээний нөхцөлийг зөвшөөрч байна',
                  style: TextStyle(fontSize: 13, color: authInk),
                ),
              ),
            ],
          ),
          if (_termsError)
            const Text(
              'Үйлчилгээний нөхцөлийг зөвшөөрнө үү.',
              style: TextStyle(color: Colors.red, fontSize: 12),
            ),
        ],
        submit: AuthButton(
          label: 'Бүртгүүлэх',
          loading: _loading,
          onPressed: _submit,
        ),
        switchLabel: 'Бүртгэлтэй юу?  Нэвтрэх',
        onSwitch: () => Navigator.pushReplacementNamed(context, '/login'),
      ),
    ),
  );
}
