import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/agent_backend_state.dart';
import '../../../state/hosts_state.dart';
import '../../common/app_dialog.dart';
import '../../theme/app_icons.dart';
import 'agent_session_list.dart';

class AgentSessionDeleteButton extends ConsumerStatefulWidget {
  const AgentSessionDeleteButton({super.key, required this.row});

  final AgentSessionRow row;

  @override
  ConsumerState<AgentSessionDeleteButton> createState() => _DeleteButtonState();
}

class _DeleteButtonState extends ConsumerState<AgentSessionDeleteButton> {
  bool _deleting = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final row = widget.row;
    if (_deleting) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    return IconButton(
      key: ValueKey('delete-${row.session.id}'),
      tooltip: row.running ? l10n.agentDeleteBusy : l10n.commonDelete,
      icon: const Icon(AppIcons.delete, size: 16),
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      onPressed: row.running ? null : _confirm,
    );
  }

  Future<void> _confirm() async {
    final l10n = context.l10n;
    final session = widget.row.session;
    final host = ref.read(activeHostProvider);
    final backend = ref.read(activeAgentBackendProvider);
    final client = ref.read(agentBackendsConnectionProvider)?.client;
    final messenger = ScaffoldMessenger.of(context);
    final title = session.title.isEmpty ? l10n.commonNewChat : session.title;
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.shellDeleteChatConfirmation(title), maxLines: 3, overflow: TextOverflow.ellipsis),
        content: SingleChildScrollView(
          child: Text([if (session.cwd.isNotEmpty) session.cwd, l10n.agentDeleteWarning].join('\n\n')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(l10n.commonCancel)),
          FilledButton(
            key: const ValueKey('agent-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialog).colorScheme.error),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.shellDeletePermanently),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    bool current() =>
        mounted &&
        ref.read(activeHostProvider) == host &&
        ref.read(activeAgentBackendProvider) == backend &&
        identical(ref.read(agentBackendsConnectionProvider)?.client, client);
    void notify(String text) {
      if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(text)));
    }

    if (!current()) return notify(l10n.shellDeleteOwnerChanged);
    if (widget.row.running) return notify(l10n.agentDeleteBusy);
    setState(() => _deleting = true);
    try {
      final result = await ref.read(agentChatProvider.notifier).deleteSession(session);
      if (current()) ref.read(agentSessionsProvider(null).notifier).removeDeleted(session.id);
      notify(result.indexPending ? l10n.agentDeleteIndexPending : l10n.shellChatsDeleted(1));
    } on DshException catch (error) {
      if (current() && error is DshRemoteException && error.code == 'agent-backends/not-found') {
        await ref.read(agentSessionsProvider(null).notifier).refresh();
      }
      notify(switch (error) {
        DshRemoteException(code: 'agent-backends/busy') => l10n.agentDeleteBusy,
        DshRemoteException(code: 'agent-backends/not-found') => l10n.shellDeleteNotFound,
        DshRemoteException(code: 'agent-backends/unsupported' || 'agent-backends/unknown-op' || 'agent-backends/not-installed') =>
          l10n.shellDeleteUnavailable,
        DshTransportException() || DshClosedException() => l10n.shellDeleteConnectionLost,
        _ => l10n.shellDeleteFailed,
      });
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }
}
