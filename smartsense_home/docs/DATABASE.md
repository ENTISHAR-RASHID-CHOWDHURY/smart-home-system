# Database

Firebase Authentication stores email and password accounts. Cloud Firestore stores homes and measurements. The client cannot write telemetry, commands, membership, secrets, or invitations.

## `users/{uid}`

Client-owned profile: `email`, `displayName`, `createdAt`, `notificationPrefs`, and `fcmToken`. The rules reject changes to any other field.

## `users/{uid}/access/summary`

Admin SDK only. `homes` is the list the app uses to discover authorized homes: `homeId`, `name`, `role`, `status`, `deviceId`.

## `homes/{homeId}`

`name`, `info`, `ownerId`, `deviceId`, `createdAt`. Members can read it. Name and description changes go through `updateHome`.

## `homes/{homeId}/members/{uid}`

`email`, `displayName`, `role`, `status`, `joinedAt`. Status is `active` or `revoked`. Only owner and admin can read the list. Writes go through invitation and role functions.

## `homes/{homeId}/devices/{deviceId}`

Controller metadata: `syncUrl`, `firmware`, `wifi`, `lastSeen`, `lastReadingAt`, `offlineNoticeSent`, and the last gas and motion flags used for edge-triggered messages.

`state/current` is the latest sanitized report, including `receivedAt`.

`secrets/auth` stores `keyHash` and is denied to every client.

## `homes/{homeId}/commands/{commandId}`

`type`, `payload`, `status`, `requestedBy`, `createdAt`, `resolvedAt`, `detail`. Status moves from `pending` to `acknowledged` or `failed`. Clients can read a command and cannot update it. `issueCommand` creates it. `deviceSync` resolves it.

## `homes/{homeId}/automation/config`

`version`, `mode`, `temperature`, `light`, `motion`, `updatedAt`, `updatedBy`. `updateAutomation` is the only writer and increments `version`.

## `homes/{homeId}/readings/{id}`

A full sanitized report at most every five minutes, with `receivedAt`. Used for the last hour and last 24 hours.

## `homes/{homeId}/rollups/{hourId}`

Running sums and counts for the hour. The app displays `sum / count` and labels it as an hourly average of controller reports. Hours with no samples are absent.

## `homes/{homeId}/invitations/{id}`

`tokenHash`, `role`, `status`, `createdBy`, `createdByName`, `expiresAt`, `acceptedBy`. The raw token is returned once by `createInvitation` and is not stored. Status is `pending`, `accepted`, `revoked`, or `expired`.

## Indexes

Composite indexes cover pending commands by time, expired invitations, and stale devices. Readings and rollups use a single range on `receivedAt` or `start`.

## Retention

Readings are the detailed record. Rollups cover the 7-day and 30-day charts. Delete readings older than the course's retention window from the Firebase console or a later scheduled job if storage grows. The current functions do not invent older samples to fill a gap.
