import 'package:alfirdaus/features/auth/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('вход по умолчанию по телефону, почта — по ссылке', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

    expect(find.text('Телефон'), findsOneWidget);
    expect(find.text('Почта'), findsNothing);
    final phone = tester.widget<TextField>(find.byType(TextField).first);
    expect(phone.keyboardType, TextInputType.phone);

    await tester.tap(find.text('Войти по почте'));
    await tester.pump();
    expect(find.text('Почта'), findsOneWidget);
    expect(find.text('Телефон'), findsNothing);
    final mail = tester.widget<TextField>(find.byType(TextField).first);
    expect(mail.keyboardType, TextInputType.emailAddress);

    await tester.tap(find.text('Войти по номеру телефона'));
    await tester.pump();
    expect(find.text('Телефон'), findsOneWidget);
  });

  testWidgets('пустая форма просит телефон и пароль', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.tap(find.text('Войти'));
    await tester.pump();
    expect(find.text('Введите номер телефона и пароль'), findsOneWidget);
  });
}
