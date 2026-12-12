# Novaorizon authentication (Flutter)

The app uses the existing Novaorizon Express API.

## Endpoints

- `POST /api/auth/login` → `{ token, user }`
- `POST /api/auth/signup` → `{ token, user }`
- `GET /api/auth/me` → current user
- `POST /api/auth/logout`

The token is sent as `Authorization: Bearer <token>` and stored with
`shared_preferences`. Requests also send `x-auth-audience: client`.

## Run

```bash
cd app
flutter pub get

# Production
flutter run

# Local API (Android emulator)
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000

# Local API (iOS simulator / desktop)
flutter run --dart-define=API_BASE_URL=http://localhost:3000
```

Default API URL: `https://api.novaorizon.com`.

## Files

- `lib/services/api_client.dart` — HTTP client and API errors
- `lib/services/auth_service.dart` — session state, login/signup/logout
- `lib/services/token_storage.dart` — persisted bearer token
- `lib/screens/login_screen.dart`
- `lib/screens/register_screen.dart`
- `lib/screens/home_screen.dart`
- `lib/auth_scope.dart` — `InheritedNotifier<AuthService>`
- `lib/main.dart` — app bootstrap and auth gate