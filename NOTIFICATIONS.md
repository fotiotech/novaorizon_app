# Notifications — what works, and why “push” is blocked for now

## Current state

| Mechanism | Status |
|---|---|
| In-app notification inbox (`/api/notifications`, list/read/delete) | Working |
| Realtime while the app is open (Pusher **Channels**) | Working — badge/list refresh in `notification_realtime_service.dart` |
| Background push (phone shows a notification when the app is closed) | **Not available yet** |
| Transactional email (order/verification/reset) via Resend | Working server-side |

## Pusher Channels is not push

Pusher Channels is a WebSocket service. A websocket only lives while the app
process is running; it cannot wake the app or draw a system notification when
the app is terminated or backgrounded by the OS. So it is not a replacement for
push notifications.

Pusher's push product (**Pusher Beams**) could be used, but it still needs:

- **Android:** an FCM/Firebase project (Beams uses FCM under the hood).
- **iOS:** an APNs key from the Apple Developer account (Apple requires APNs for
  all iOS push, no provider can bypass it).

So “no Firebase credentials” means “no reliable background push” with any
provider — Firebase, OneSignal, Pusher Beams, or an in-house sender all end at
FCM/APNs.

## What can be done without push credentials

1. **In-app notifications** (already done): the bell, inbox, mark-read, and
   realtime updates while the app is open.
2. **Email/SMS for critical events** (Resend is configured server-side; SMS
   provider can be added): order confirmations, shipping updates, password
   resets. The app already receives verification/password-reset deep links.
3. **Local notifications while the app is foregrounded** (optional): when a
   Pusher event arrives, show a local notification banner. This is cosmetic —
   nothing arrives when the app is closed.

## When credentials become available

The app-side deep-link routing is already complete, so the remaining work is:

1. Server: device-token registration endpoint + a small sender abstraction
   (FCM HTTP v1 for Android, APNs token auth for iOS, or Pusher Beams).
2. App: request permission, register the device token, handle tap → open the
   target screen via `notification.data.href` (already supported by the
   notification screen).
3. Add credentials as Railway environment variables (server) and
   `google-services.json` / APNs key (apps) — never commit them.

Nothing else in the current notification code needs to change.
