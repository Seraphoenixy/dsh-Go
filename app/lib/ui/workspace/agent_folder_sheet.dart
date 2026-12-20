// Working folder for external agents' new sessions. Independent of DSH
// workspaces: the host's agent directory endpoint or a typed path, stored per
// host in AgentFolderPrefs.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/agent_backend_state.dart';
import '../../state/agent_folder_state.dart';
import '../../state/host_directory_source.dart';
import '../common/app_sheet.dart';
import '../common/list_page_row.dart';
import '../common/sheet_title_bar.dart';
import '../features/feature_widgets.dart';
import '../theme/app_icons.dart';
import 'directory_picker.dart';
import 'workspace_format.dart';

Future<void> showAgentFolderSheet(BuildContext context) async {
  await showAppSheet<void>(
    context,
    isScrollControlled: true,
    builder: (_) => const AgentFolderSheet(),
  );
}

String _folderName(String path) =>
    path.split(RegExp(r'[/\\]')).where((part) => part.isNotEmpty).lastOrNull ?? path;

class AgentFolderSheet extends ConsumerWidget {
  const AgentFolderSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final native = hasDesktopHistory(ref.watch(activeAgentBackendProvider) ?? '');
    final prefs = native ? null : ref.watch(agentFolderPrefsProvider);
    final connection = ref.watch(agentBackendsConnectionProvider);
    final source = ref.watch(agentDirectorySourceProvider);
    final local = connection?.isLocal ?? false;
    final selected = native ? ref.watch(nativeChatFolderProvider) : prefs?.selected;
    final recent = [
      for (final path in prefs?.recent ?? const <String>[])
        if (path != selected) path,
    ];

    Future<void> select(String? path) async {
      if (native) {
        ref.read(nativeChatFolderProvider.notifier).select(path);
      } else {
        await ref.read(agentFolderPrefsProvider.notifier).select(path);
      }
      if (context.mounted) Navigator.of(context).pop();
    }

    Future<void> browse(String? start, {bool typed = false}) async {
      if (source == null || !source.canBrowse) return;
      final picked = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => DirectoryBrowserPage(
            source: source,
            local: local,
            start: start,
            typed: typed,
            confirmLabel: l10n.remoteDirectoryChoose,
          ),
        ),
      );
      if (picked != null && context.mounted && ref.read(agentBackendsConnectionProvider) == connection) {
        await select(picked);
      }
    }

    Future<void> typePath() async {
      final path = await askFolderPath(context);
      if (path == null || !context.mounted) return;
      if (source?.canBrowse == true) {
        await browse(path, typed: true);
      } else {
        await select(path);
      }
    }

    const margin = EdgeInsets.fromLTRB(SheetTitleBar.inset, 0, SheetTitleBar.inset, 12);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetTitleBar(l10n.botsWorkingFolder),
              if (connection == null)
                const FeatureOffline()
              else ...[
                SheetGroup(
                  margin: margin,
                  children: [
                    if (selected != null)
                      ListPageRow(
                        icon: AppIcons.folder,
                        title: _folderName(selected),
                        subtitle: displayPath(selected, local: local),
                        onTap: source?.canBrowse == true ? () => browse(selected) : null,
                      ),
                    ListPageRow(
                      icon: AppIcons.defaultFolder,
                      title: l10n.viewEmptyHostDefaultDirectory,
                      onTap: () => select(null),
                    ),
                  ],
                ),
                if (recent.isNotEmpty)
                  SheetGroup(
                    title: l10n.remoteDirectoryRecent,
                    margin: margin,
                    children: [
                      for (final path in recent)
                        ListPageRow(
                          icon: AppIcons.history,
                          title: _folderName(path),
                          subtitle: displayPath(path, local: local),
                          onTap: () => select(path),
                        ),
                    ],
                  ),
                SheetGroup(
                  margin: margin,
                  children: [
                    if (source?.canBrowse == true)
                      ListPageRow(
                        icon: AppIcons.folderOpen,
                        title: l10n.remoteDirectoryPickerTitle,
                        onTap: () => browse(selected),
                      ),
                    ListPageRow(
                      icon: AppIcons.enterPath,
                      title: l10n.remoteDirectoryEnterPath,
                      chevron: false,
                      onTap: typePath,
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }
}
