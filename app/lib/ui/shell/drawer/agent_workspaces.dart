import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../state/session_search.dart' show folderLabel;
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';

typedef AgentSessionRow = ({AgentSessionSummary session, bool running, bool current});
typedef AgentWorkspace = ({String id, String path, String label, List<AgentSessionRow> rows});

// The host can be Windows even when the client is Android. Only normalize
// the grouping key, never the directory passed to the native backend.
String agentFolderKey(String? path) {
  if (path == null || path.isEmpty) return '';
  final windows = RegExp(r'^[a-zA-Z]:[/\\]').hasMatch(path) || path.startsWith(r'\\');
  if (!windows) return path == '/' ? path : path.replaceFirst(RegExp(r'/+$'), '');
  return path.replaceAll('\\', '/').toLowerCase().replaceFirst(RegExp(r'/+$'), '');
}

/// Catalog order is newest first, so insertion order also orders workspaces.
List<AgentWorkspace> agentWorkspaces(List<AgentSessionRow> rows) {
  final groups = <String, List<AgentSessionRow>>{};
  final names = <String, int>{};
  for (final row in rows) {
    final path = row.session.cwd;
    final group = groups.putIfAbsent(agentFolderKey(path), () => []);
    if (group.isEmpty) {
      final name = folderLabel(path) ?? '';
      names[name] = (names[name] ?? 0) + 1;
    }
    group.add(row);
  }
  return groups.entries.map((entry) {
    final path = entry.value.first.session.cwd;
    final name = folderLabel(path) ?? '';
    return (id: entry.key, path: path, label: names[name] == 1 ? name : path, rows: entry.value);
  }).toList();
}

class AgentWorkspaceHeader extends StatelessWidget {
  const AgentWorkspaceHeader({
    super.key,
    required this.workspace,
    required this.expanded,
    required this.onToggle,
    required this.onNewChat,
  });

  final AgentWorkspace workspace;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onNewChat;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = workspace.label.isEmpty ? l10n.remoteWorkspaceUngrouped : workspace.label;
    final ink = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            expanded: expanded,
            child: Tooltip(
              message: workspace.path,
              child: InkWell(
                onTap: onToggle,
                borderRadius: AppShape.radiusMd,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  child: Row(
                    children: [
                      Icon(expanded ? AppIcons.expand : AppIcons.disclosure, size: 13, color: ink),
                      const SizedBox(width: 6),
                      Icon(expanded ? AppIcons.folderOpen : AppIcons.folder, size: 17, color: ink),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(workspace.rows.length.toString(), style: Theme.of(context).textTheme.labelSmall?.copyWith(color: ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (workspace.path.isNotEmpty)
          IconButton(
            tooltip: l10n.remoteWorkspaceNewChatHere,
            icon: const Icon(AppIcons.newChat, size: 17),
            onPressed: onNewChat,
          ),
      ],
    );
  }
}
