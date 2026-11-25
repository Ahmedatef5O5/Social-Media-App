import 'package:flutter/material.dart';

import '../localization/l10n_extension.dart';
import 'outgoing_message_coordinator.dart';

class OutgoingStatus extends StatelessWidget {
  const OutgoingStatus({super.key, required this.phase, required this.onRetry});
  final OutgoingPhase? phase;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final current = phase;
    if (current == null ||
        current == OutgoingPhase.confirmed ||
        current == OutgoingPhase.canceled) {
      return const SizedBox.shrink();
    }
    if (current == OutgoingPhase.failed ||
        current == OutgoingPhase.outcomeUnknown) {
      final label =
          current == OutgoingPhase.failed
              ? context.l10n.failedToSendYour
              : context.l10n.outgoingOutcomeUnknown;
      return TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh, size: 16),
        label: Text('$label  ${context.l10n.retry}'),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Text(
        context.l10n.outgoingSending,
        style: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }
}
