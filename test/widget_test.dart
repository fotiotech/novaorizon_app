import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";

import "package:novaorizon/auth_scope.dart";
import "package:novaorizon/screens/login_screen.dart";
import "package:novaorizon/services/auth_service.dart";

void main() {
  testWidgets("renders the sign-in form", (tester) async {
    final auth = AuthService();
    await tester.pumpWidget(
      AuthScope(
        notifier: auth,
        child: MaterialApp(home: LoginScreen(onRegister: () {})),
      ),
    );

    expect(find.text("Sign in to continue"), findsOneWidget);
    expect(find.text("Sign in"), findsOneWidget);
  });
}
