# Backend

The backend is Firebase Authentication, Cloud Firestore, Cloud Messaging, and the Cloud Functions in `firebase/functions/index.js`.

## Callable functions

All of these require a signed-in Firebase user.

| Function | Who | Effect |
| --- | --- | --- |
| `createHome` | Any user, up to 3 owned homes | Creates the home, owner membership, device record, key hash, and manual automation. Returns the device key once. |
| `updateHome` | Owner or admin | Updates the name and description and the name stored on each member's access list. |
| `updateAutomation` | Owner or admin | Validates thresholds and saves a new version. |
| `issueCommand` | Owner, admin, or member | Creates a pending command. Guests are rejected. Appliance commands are rejected while mode is automatic. |
| `createInvitation` | Owner | Stores a token hash and returns the token and QR payload once. Roles are admin, member, or guest. Expiry is 1 hour, 24 hours, or 7 days. |
| `previewInvitation` | Signed-in user | Checks the token without accepting it. |
| `acceptInvitation` | Signed-in user | Creates or restores membership and access. |
| `revokeInvitation` | Owner | Revokes a pending invitation. |
| `updateMemberRole` | Owner | Changes admin, member, or guest. The owner record stays owner. |
| `revokeMember` | Owner, or admin for a guest | Marks the member revoked and removes the home from that person's access list. |
| `rotateDeviceKey` | Owner | Replaces the key hash and returns the new key once. |

## HTTP function

`deviceSync` is public at the Cloud Run invoker layer and rejects any request whose device key does not match `secrets/auth.keyHash`. It sanitizes the body, writes `state/current`, updates `lastSeen`, stores history on a five-minute cadence, applies command results, and returns pending commands plus the automation document.

A gas alert or PIR movement sends a message only on the rising edge, and only to members whose preference allows it and whose profile has an FCM token. A missing token skips delivery. It does not create an in-app fake alert.

## Scheduled functions

| Function | Cadence | Effect |
| --- | --- | --- |
| `expireCommands` | 2 minutes | Fails pending commands older than 90 seconds. |
| `expireInvitations` | 24 hours | Marks pending invitations past `expiresAt`. |
| `notifyStaleDevices` | 5 minutes | Notifies once when `lastSeen` is older than 2 minutes. |

`deviceSync` and `issueCommand` also expire overdue commands for that home, so a connected controller does not wait for the scheduler.

## Rules

`firebase/firestore.rules` is the client boundary. Device secrets, readings, rollups, commands, members, invitations, automation, and the access summary are not client-writable. Membership reads of the member list are limited to owner and admin. Every other home read requires an active member document.

## Deploy

From the Flutter project root, after `firebase login` and a `.firebaserc` project id:

```text
firebase deploy --only firestore:rules,firestore:indexes,functions
```

Copy the deployed `deviceSync` URL if it differs from `https://us-central1-PROJECT.cloudfunctions.net/deviceSync`. Put that URL in `config.py`. Set `DEVICE_SYNC_URL` on the function if new homes should receive a different URL.

Cloud Functions and scheduled jobs require the Blaze plan. Use the free-tier quotas for a course project and keep `maxInstances` at 5, which the function file already sets.
