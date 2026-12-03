import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:sub_berry_app/config/demo_payment_config.dart';
import 'package:sub_berry_app/screens/demo_payment_screens.dart';

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _openDemoPaymentFlow(
  WidgetTester tester, {
  DemoPaymentMethod method = DemoPaymentMethod.googlePay,
}) async {
  _useTallViewport(tester);
  await tester.pumpWidget(
    MaterialApp(
      home: DemoPaymentOptionsScreen(onContinueWithRazorpay: () {}),
    ),
  );
  await tester.ensureVisible(find.text(method.label));
  await tester.tap(find.text(method.label));
  await tester.pump();
  await tester.ensureVisible(find.text('Continue'));
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
}

Future<void> _submitOutcome(
  WidgetTester tester,
  DemoPaymentOutcome outcome, {
  String buttonText = 'Pay ₹100',
}) async {
  await tester.ensureVisible(find.text(outcome.label));
  await tester.tap(find.text(outcome.label));
  await tester.pump();
  await tester.ensureVisible(find.text(buttonText));
  await tester.tap(find.text(buttonText));
  await tester.pump(const Duration(milliseconds: 950));
  await tester.pumpAndSettle();
}

void main() {
  test('demo payments require both a debug build and the explicit flag', () {
    expect(
      demoPaymentsEnabledFor(debugBuild: true, flagEnabled: true),
      isTrue,
    );
    expect(
      demoPaymentsEnabledFor(debugBuild: true, flagEnabled: false),
      isFalse,
    );
    expect(
      demoPaymentsEnabledFor(debugBuild: false, flagEnabled: true),
      isFalse,
    );
    expect(
      demoPaymentsEnabledFor(debugBuild: false, flagEnabled: false),
      isFalse,
    );
  });

  testWidgets('UPI options select and continue into an isolated demo flow', (
    tester,
  ) async {
    _useTallViewport(tester);
    var razorpayRequested = false;
    await tester.pumpWidget(
      MaterialApp(
        home: DemoPaymentOptionsScreen(
          onContinueWithRazorpay: () => razorpayRequested = true,
        ),
      ),
    );

    for (final method in [
      DemoPaymentMethod.googlePay,
      DemoPaymentMethod.phonePe,
      DemoPaymentMethod.paytm,
      DemoPaymentMethod.bhimUpi,
    ]) {
      await tester.ensureVisible(find.text(method.label));
      await tester.tap(find.text(method.label));
      await tester.pump();
      final continueButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Continue'),
      );
      expect(continueButton.onPressed, isNotNull);
    }

    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('DEMO MODE · NOT A REAL PAYMENT'), findsOneWidget);
    expect(find.text('BHIM UPI'), findsOneWidget);
    expect(find.text('Subberry'), findsOneWidget);
    expect(find.text('₹100'), findsOneWidget);
    expect(find.text('Pay ₹100'), findsOneWidget);
    expect(razorpayRequested, isFalse);
  });

  testWidgets('Cards continue through the existing Checkout callback', (
    tester,
  ) async {
    _useTallViewport(tester);
    var razorpayRequested = false;
    await tester.pumpWidget(
      MaterialApp(
        home: DemoPaymentOptionsScreen(
          onContinueWithRazorpay: () => razorpayRequested = true,
        ),
      ),
    );

    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Cards'));
    await tester.tap(find.text('Cards'));
    await tester.pump();
    await tester.tap(find.text('Continue'));

    expect(razorpayRequested, isTrue);
  });

  testWidgets('successful simulation shows local demo membership receipt', (
    tester,
  ) async {
    await _openDemoPaymentFlow(tester);
    await _submitOutcome(tester, DemoPaymentOutcome.successful);

    expect(find.text('Payment Successful'), findsOneWidget);
    expect(find.text('Amount Paid'), findsOneWidget);
    expect(find.text('₹100'), findsOneWidget);
    expect(find.text('Payment Method'), findsOneWidget);
    expect(find.text('Google Pay'), findsOneWidget);
    expect(find.text('Basic Membership'), findsOneWidget);
    expect(find.text('Demo Active'), findsOneWidget);
    expect(find.textContaining('30 days'), findsOneWidget);
    expect(find.textContaining('DEMO-'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Explore Discounts preview'), findsOneWidget);
  });

  testWidgets('Explore Discounts preview remains clearly demo-only', (
    tester,
  ) async {
    await _openDemoPaymentFlow(tester);
    await _submitOutcome(tester, DemoPaymentOutcome.successful);
    await tester.ensureVisible(find.text('Explore Discounts preview'));
    await tester.tap(find.text('Explore Discounts preview'));
    await tester.pumpAndSettle();

    expect(find.text('Discounts preview'), findsOneWidget);
    expect(
      find.textContaining('Real offers are not unlocked'),
      findsOneWidget,
    );
  });

  testWidgets('failed demo payment supports retry and method change', (
    tester,
  ) async {
    await _openDemoPaymentFlow(tester);
    await _submitOutcome(tester, DemoPaymentOutcome.failed);

    expect(find.text('Payment Failed'), findsOneWidget);
    expect(find.text('Retry Payment'), findsOneWidget);
    expect(find.text('Change Payment Method'), findsOneWidget);
    await tester.ensureVisible(find.text('Retry Payment'));
    await tester.tap(find.text('Retry Payment'));
    await tester.pumpAndSettle();
    expect(find.text('Pay ₹100'), findsOneWidget);

    await tester.tap(find.text('Payment Failed'));
    await tester.tap(find.text('Pay ₹100'));
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change Payment Method'));
    await tester.pumpAndSettle();

    expect(find.text('UPI Payment Options'), findsOneWidget);
    expect(find.text('Other Payment Options'), findsOneWidget);
  });

  testWidgets('pending demo payment can be checked and returned to', (
    tester,
  ) async {
    await _openDemoPaymentFlow(tester);
    await _submitOutcome(tester, DemoPaymentOutcome.pending);

    expect(find.text('Payment Pending'), findsOneWidget);
    expect(find.text('Check Demo Status'), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
    await tester.ensureVisible(find.text('Check Demo Status'));
    await tester.tap(find.text('Check Demo Status'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Still processing in this demo'),
      findsOneWidget,
    );
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Pay ₹100'), findsOneWidget);
  });

  testWidgets('cancelled demo payment returns to payment options', (
    tester,
  ) async {
    await _openDemoPaymentFlow(tester);
    await _submitOutcome(tester, DemoPaymentOutcome.cancelled);

    expect(find.text('Payment Cancelled'), findsOneWidget);
    await tester.ensureVisible(find.text('Return to payment options'));
    await tester.tap(find.text('Return to payment options'));
    await tester.pumpAndSettle();
    expect(find.text('UPI Payment Options'), findsOneWidget);
  });

  testWidgets('QR demo uses non-payment payload and supports simulation', (
    tester,
  ) async {
    await _openDemoPaymentFlow(
      tester,
      method: DemoPaymentMethod.qr,
    );

    expect(demoPaymentQrPayload, 'SUBBERRY-DEMO-NOT-PAYABLE-v1');
    expect(demoPaymentQrPayload, isNot(startsWith('upi:')));
    await tester.ensureVisible(find.text('Demo QR – Not payable'));
    expect(find.text('Demo QR – Not payable'), findsOneWidget);
    expect(find.text('Scan & Pay ₹100'), findsOneWidget);
    expect(find.text('Google Pay'), findsOneWidget);
    expect(find.text('PhonePe'), findsOneWidget);
    expect(find.text('Paytm'), findsOneWidget);
    expect(find.text('BHIM UPI'), findsOneWidget);
    await _submitOutcome(
      tester,
      DemoPaymentOutcome.successful,
      buttonText: 'Simulate Payment',
    );

    expect(find.text('Payment Successful'), findsOneWidget);
    expect(find.text('UPI QR'), findsOneWidget);
  });
}
