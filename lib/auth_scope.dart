import "package:material_ui/material_ui.dart";

import "services/auth_service.dart";

class AuthScope extends InheritedNotifier<AuthService> {
  const AuthScope({super.key, required super.notifier, required super.child});

  static AuthService of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AuthScope>();
    assert(scope != null, "AuthScope was not found above this context.");
    return scope!.notifier!;
  }
}
