import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/formatters.dart';
import '../../providers/app_providers.dart';
import '../../widgets/common.dart';

class DoorLogScreen extends ConsumerWidget {
  const DoorLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(doorLogProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Door log')),
      body: log.when(
        loading: () => const LoadingView(label: 'Loading door log'),
        error: (error, _) => ErrorState(
          message: messageFromObject(error),
          onRetry: () => ref.invalidate(doorLogProvider),
        ),
        data: (entries) {
          if (entries.isEmpty) {
            return const EmptyState(
              title: 'No door events yet',
              message: 'Opens and closes appear here after the controller reports them.',
              icon: Icons.meeting_room_outlined,
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final entry = entries[index];
              return AppCard(
                child: Column(
                  children: [
                    KeyValueRow(
                      label: 'Action',
                      value: entry.action == 'open'
                          ? 'Opened'
                          : entry.action == 'close'
                              ? 'Closed'
                              : 'Unknown',
                    ),
                    KeyValueRow(label: 'Who', value: entry.actorName),
                    KeyValueRow(label: 'Source', value: entry.source),
                    KeyValueRow(label: 'When', value: formatTimestamp(entry.createdAt)),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
