# novaorizon

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Local configuration

The seller onboarding page lives in the admin web app. When running the
customer app locally, point both the API and the admin/web hosts at your local
services so "Become a seller" opens the local 3-step onboarding:

```bash
flutter run \
  --dart-define=API_BASE_URL=http://10.0.2.2:3000 \
  --dart-define=ADMIN_BASE_URL=http://10.0.2.2:3001 \
  --dart-define=WEB_BASE_URL=http://10.0.2.2:3002
```