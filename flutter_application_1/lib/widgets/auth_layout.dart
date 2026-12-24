import 'package:flutter/material.dart';

const authBackground = Color(0xfff6f5f0);
const authGreen = Color(0xff355c47);
const authInk = Color(0xff232e29);
const authMuted = Color(0xff7d8782);

class AuthLayout extends StatelessWidget {
  const AuthLayout({
    super.key,
    required this.onBack,
    required this.title,
    required this.subtitle,
    required this.fields,
    required this.submit,
    required this.switchLabel,
    required this.onSwitch,
    this.photo,
  });

  final VoidCallback onBack, onSwitch;
  final String title, subtitle, switchLabel;
  final Widget? photo;
  final List<Widget> fields;
  final Widget submit;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: authBackground,
    body: SafeArea(
      minimum: const EdgeInsets.only(top: 52, bottom: 38),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: LayoutBuilder(
            builder: (context, size) => SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: size.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconButton.filled(
                          tooltip: 'Буцах',
                          onPressed: onBack,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: authInk,
                            fixedSize: const Size.square(44),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.arrow_back, size: 20),
                        ),
                        if (photo != null) ...[
                          const SizedBox(height: 24),
                          photo!,
                        ],
                        SizedBox(height: photo == null ? 34 : 24),
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 28,
                            height: 34 / 28,
                            fontWeight: FontWeight.w600,
                            color: authInk,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 20 / 14,
                            color: authMuted,
                          ),
                        ),
                        const SizedBox(height: 32),
                        ...fields,
                        const SizedBox(height: 24),
                      ],
                    ),
                    Column(
                      children: [
                        submit,
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: onSwitch,
                          child: Text(
                            switchLabel,
                            style: const TextStyle(
                              fontSize: 14,
                              color: authGreen,
                              fontWeight: FontWeight.w500,
                            ),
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
      ),
    ),
  );
}

class AuthButton extends StatelessWidget {
  const AuthButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.welcome = false,
  });
  final String label;
  final VoidCallback onPressed;
  final bool loading, welcome;
  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: Size(double.infinity, welcome ? 56 : 60),
      backgroundColor: authGreen,
      disabledBackgroundColor: authGreen,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(welcome ? 16 : 30),
      ),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    onPressed: loading ? null : onPressed,
    child: loading
        ? const SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(
              color: Colors.white,
              strokeWidth: 2,
            ),
          )
        : Text(label),
  );
}

class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.controller,
    required this.hint,
    required this.validator,
    required this.autofillHints,
    this.keyboardType,
    this.obscureText = false,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
    this.suffixIcon,
  });
  final String label, hint;
  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final List<String> autofillHints;
  final TextInputType? keyboardType;
  final bool obscureText;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 15,
      height: 1.4,
      color: Color(0xFF24332B),
      fontWeight: FontWeight.w500,
    );
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 16 / 12,
                    color: Color(0xFF858B86),
                  ),
                ),
                const SizedBox(height: 5),
                Semantics(
                  label: label,
                  child: TextFormField(
                    controller: controller,
                    validator: validator,
                    autofillHints: autofillHints,
                    obscureText: obscureText,
                    keyboardType: keyboardType,
                    textInputAction: textInputAction,
                    onFieldSubmitted: onSubmitted,
                    style: style,
                    decoration: InputDecoration(
                      isCollapsed: true,
                      filled: false,
                      hintText: hint,
                      hintStyle: style.copyWith(
                        color: const Color(0xFF929892),
                        fontWeight: FontWeight.w400,
                      ),
                      errorMaxLines: 3,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (suffixIcon != null)
            ValueListenableBuilder(
              valueListenable: controller,
              builder: (context, value, child) => value.text.isEmpty
                  ? const SizedBox.shrink()
                  : SizedBox.square(dimension: 40, child: child),
              child: suffixIcon,
            ),
        ],
      ),
    );
  }
}
