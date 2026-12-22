import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidden = true;

  /// Обычный вход — по номеру телефона; почта остаётся запасным путём.
  bool _byPhone = true;
  String? _error;

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = _byPhone ? 'Введите номер телефона и пароль' : 'Введите почту и пароль');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).session.login(_email.text, _password.text);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: Image.asset('assets/logo.png', height: 84)),
                    const SizedBox(height: 18),
                    const Text('Аль Фирдаус',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Brand.graphite)),
                    const SizedBox(height: 6),
                    const Text('Строительная компания',
                        textAlign: TextAlign.center, style: TextStyle(color: Brand.gold, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 32),
                    TextField(
                      controller: _email,
                      key: ValueKey(_byPhone),
                      keyboardType: _byPhone ? TextInputType.phone : TextInputType.emailAddress,
                      autofillHints: _byPhone
                          ? const [AutofillHints.telephoneNumber, AutofillHints.username]
                          : const [AutofillHints.email, AutofillHints.username],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: _byPhone ? 'Телефон' : 'Почта',
                        hintText: _byPhone ? '0555 123 456' : null,
                        prefixIcon: Icon(_byPhone ? Icons.phone_outlined : Icons.mail_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _password,
                      obscureText: _hidden,
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Пароль',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _hidden = !_hidden),
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: const TextStyle(color: Brand.danger)),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                              width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Войти'),
                    ),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                                _byPhone = !_byPhone;
                                _email.clear();
                                _error = null;
                              }),
                      child: Text(_byPhone ? 'Войти по почте' : 'Войти по номеру телефона'),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Вход тот же, что на alfirdaus.buildos.kg. Доступ выдаёт руководитель компании.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Brand.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
