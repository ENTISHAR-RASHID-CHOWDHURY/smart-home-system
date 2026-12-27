import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/permissions.dart';
import '../../providers/app_providers.dart';
import '../../widgets/common.dart';

class PeopleScreen extends ConsumerWidget {
  const PeopleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(activeHomeProvider);
    final members = ref.watch(membersProvider);
    final invitations = ref.watch(invitationsProvider);
    final actor = home?.role ?? HomeRole.unknown;
    return Scaffold(
      appBar: AppBar(title: const Text('People')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionHeader('Access'),
          members.when(
            loading: () => const LoadingView(label: 'Loading people'),
            error: (error, _) => ErrorState(message: messageFromObject(error)),
            data: (people) {
              if (people.isEmpty) return const Text('No access records.');
              return Column(
                children: [
                  for (final person in people)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(person.displayName, style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(person.email.isEmpty ? person.uid : person.email),
                            const SizedBox(height: 8),
                            KeyValueRow(label: 'Role', value: person.role.label),
                            KeyValueRow(label: 'Status', value: person.status),
                            KeyValueRow(label: 'Joined', value: formatTimestamp(person.joinedAt)),
                            if (person.role == HomeRole.guest) ...[
                              KeyValueRow(label: 'Fan and lights', value: person.canControl ? 'Allowed' : 'View only'),
                              KeyValueRow(label: 'Door', value: person.canOpenDoor ? 'Allowed' : 'Blocked'),
                              KeyValueRow(label: 'Access ends', value: formatTimestamp(person.accessUntil)),
                            ],
                            if (actor.canChangeRoles && person.role == HomeRole.guest && person.status == 'active' && home != null)
                              Wrap(
                                spacing: 8,
                                children: [
                                  TextButton(
                                    onPressed: () async {
                                      try {
                                        await ref.read(invitationServiceProvider).updateGuestAccess(
                                              homeId: home.homeId,
                                              memberId: person.uid,
                                              canControl: !person.canControl,
                                              canOpenDoor: person.canOpenDoor,
                                              accessHours: null,
                                            );
                                      } catch (error) {
                                        if (!context.mounted) return;
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageFromObject(error))));
                                      }
                                    },
                                    child: Text(person.canControl ? 'Block fan and lights' : 'Allow fan and lights'),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      try {
                                        await ref.read(invitationServiceProvider).updateGuestAccess(
                                              homeId: home.homeId,
                                              memberId: person.uid,
                                              canControl: person.canControl,
                                              canOpenDoor: !person.canOpenDoor,
                                              accessHours: null,
                                            );
                                      } catch (error) {
                                        if (!context.mounted) return;
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageFromObject(error))));
                                      }
                                    },
                                    child: Text(person.canOpenDoor ? 'Block door' : 'Allow door'),
                                  ),
                                ],
                              ),
                            if (actor.canChangeRoles && person.role != HomeRole.owner && person.status == 'active')
                              DropdownButton<HomeRole>(
                                value: person.role == HomeRole.unknown ? HomeRole.member : person.role,
                                items: const [
                                  DropdownMenuItem(value: HomeRole.admin, child: Text('Admin')),
                                  DropdownMenuItem(value: HomeRole.member, child: Text('Member')),
                                  DropdownMenuItem(value: HomeRole.guest, child: Text('Guest')),
                                ],
                                onChanged: (role) async {
                                  if (role == null || role == person.role || home == null) return;
                                  try {
                                    await ref.read(invitationServiceProvider).updateRole(
                                          homeId: home.homeId,
                                          memberId: person.uid,
                                          role: role,
                                        );
                                  } catch (error) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageFromObject(error))));
                                  }
                                },
                              ),
                            if (actor.canRevoke(person.role) && person.status == 'active')
                              TextButton(
                                onPressed: () async {
                                  if (home == null) return;
                                  try {
                                    await ref.read(invitationServiceProvider).revokeMember(
                                          homeId: home.homeId,
                                          memberId: person.uid,
                                        );
                                  } catch (error) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageFromObject(error))));
                                  }
                                },
                                child: const Text('Revoke access'),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SectionHeader('Invitations'),
          invitations.when(
            loading: () => const LoadingView(label: 'Loading invitations'),
            error: (error, _) => ErrorState(message: messageFromObject(error)),
            data: (items) {
              if (items.isEmpty) return const Text('No invitations.');
              return Column(
                children: [
                  for (final invite in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        child: Column(
                          children: [
                            KeyValueRow(label: 'Role', value: invite.role.label),
                            KeyValueRow(label: 'Status', value: invite.displayStatus),
                            KeyValueRow(label: 'Expires', value: formatTimestamp(invite.expiresAt)),
                            KeyValueRow(label: 'Created by', value: invite.createdByName),
                            if (actor.canInvite && invite.displayStatus == 'pending')
                              TextButton(
                                onPressed: () async {
                                  if (home == null) return;
                                  try {
                                    await ref.read(invitationServiceProvider).revoke(
                                          homeId: home.homeId,
                                          invitationId: invite.id,
                                        );
                                  } catch (error) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageFromObject(error))));
                                  }
                                },
                                child: const Text('Revoke invitation'),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
