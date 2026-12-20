// Native mirror of the official in-app folder browser
// (`dsh-client-ui-directory-picker-browse`): a sheet with where to start
// (the home folder, the engine's default folder, the phone's storage, recent
// places), then a full page that walks the host's folders one level at a
// time through `directoryPicker/list` — breadcrumb capsules on top, folders
// only, 「新建文件夹」 through `directoryPicker/createDirectory`. Remote hosts
// browse their own disks through the same calls.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../runtime/local_paths.dart';
import '../../state/agent_backends_scan_state.dart' show agentBackendsConnectionProvider;
import '../../state/connection_state.dart';
import '../../state/host_directory_source.dart';
import '../../state/hosts_state.dart' show HostKind;
import '../../state/sessions_state.dart' show localWorkspaceDir;
import '../../state/settings_state.dart';
import '../../state/workspaces_state.dart';
import '../common/app_sheet.dart';
import '../common/breadcrumb_row.dart';
import '../common/fade_in.dart';
import '../common/list_page_row.dart';
import '../common/sheet_title_bar.dart';
import '../features/feature_kit.dart' show QuietSpinner;
import '../features/feature_widgets.dart';
import '../providers/provider_widgets.dart' show FormBottomBar;
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'text_prompt.dart';
import 'workspace_format.dart';

/// Picks a folder on the active host; null when dismissed. [confirmLabel]
/// is the verb on the browser's button (「添加」 → 「添加「dsh-app」」).
Future<String?> showDirectoryPicker(
  BuildContext context, {
  String? title,
  String? confirmLabel,
  HostDirectorySource? source,
  List<String>? recent,
  void Function(ModalRoute<Object?> route, Route<dynamic>? nextRoute)? onRouteChanged,
}) {
  final l10n = context.l10n;
  return showAppSheet<String>(
    context,
    isScrollControlled: true,
    onRouteChanged: onRouteChanged,
    builder: (_) => DirectoryLocationsSheet(
      title: title ?? l10n.remoteDirectoryPickerTitle,
      confirmLabel: confirmLabel ?? l10n.remoteDirectoryChoose,
      source: source,
      recent: recent,
      onRouteChanged: onRouteChanged,
    ),
  );
}

/// One place to start browsing from.
class DirectoryShortcut {
  const DirectoryShortcut(this.icon, this.title, this.path, {this.subtitle});

  final IconData icon;
  final String title;

  /// Null: the host's home folder (its path is known only after listing).
  final String? path;
  final String? subtitle;
}

/// Where to start: the home folder and the engine's default folder; on the
/// phone also its shared storage (when the engine can see it).
List<DirectoryShortcut> directoryShortcuts({required bool local, required bool phoneStorage, String? workingDir}) {
  if (local) {
    return [
      DirectoryShortcut(
        AppIcons.defaultFolder,
        appL10n.remoteDirectoryDefault,
        localWorkspaceDir,
        subtitle: displayPath(localWorkspaceDir, local: true),
      ),
      // HarmonyOS: the sandbox lets the engine at its default folder and no further.
      if (!LocalPaths.noGuest) DirectoryShortcut(AppIcons.home, appL10n.remoteDirectoryHome, localHome, subtitle: '~'),
      if (phoneStorage) ...[
        DirectoryShortcut(AppIcons.phoneStorage, appL10n.remoteDirectoryPhoneStorage, phoneStorageRoot),
        DirectoryShortcut(
          AppIcons.downloads,
          appL10n.remoteDirectoryDownloads,
          '$phoneStorageRoot/Download',
          subtitle: appL10n.remoteDirectoryDownloadsPath,
        ),
        DirectoryShortcut(
          AppIcons.document,
          appL10n.remoteDirectoryDocuments,
          '$phoneStorageRoot/Documents',
          subtitle: appL10n.remoteDirectoryDocumentsPath,
        ),
      ],
    ];
  }
  return [
    DirectoryShortcut(AppIcons.home, appL10n.remoteDirectoryHome, null, subtitle: '~'),
    if (workingDir != null && workingDir.isNotEmpty)
      DirectoryShortcut(AppIcons.defaultFolder, appL10n.remoteDirectoryDefault, workingDir, subtitle: workingDir),
  ];
}

/// The picker's first step (a sheet): places to start, recent places,
/// 「输入路径」.
class DirectoryLocationsSheet extends ConsumerWidget {
  const DirectoryLocationsSheet({
    super.key,
    required this.title,
    required this.confirmLabel,
    this.source,
    this.recent,
    this.onRouteChanged,
  });

  final String title;
  final String confirmLabel;
  final HostDirectorySource? source;
  final List<String>? recent;
  final void Function(ModalRoute<Object?> route, Route<dynamic>? nextRoute)? onRouteChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final conn = ref.watch(activeConnectionProvider).value;
    final local = conn?.isLocal ?? true;
    final phoneStorage = ref.watch(settingsProvider.select((s) => s.phoneStorage));
    final hostSource = source ?? dshHostDirectorySource(conn);
    final storedRecent = ref.watch(workspacePrefsProvider.select((p) => p.recent));
    final List<String> recentPaths = [...?recent, if (recent == null) ...storedRecent];
    final shortcuts = directoryShortcuts(local: local, phoneStorage: phoneStorage, workingDir: conn?.workingDirectory);
    final canBrowse = hostSource?.canBrowse ?? false;
    final known = {for (final s in shortcuts) ?s.path};
    final places = [
      for (final p in recentPaths)
        if (!known.contains(p)) p,
    ];

    Future<void> browse(String? path, {bool typed = false}) async {
      final navigator = Navigator.of(context);
      final route = _DirectoryPickerRoute<String>(
        builder: (_) => DirectoryBrowserPage(
          start: path,
          typed: typed,
          confirmLabel: confirmLabel,
          source: hostSource,
          local: local,
          onRouteChanged: onRouteChanged,
        ),
        onRouteChanged: onRouteChanged,
      );
      onRouteChanged?.call(route, null);
      final picked = await navigator.push(route);
      onRouteChanged?.call(route, null);
      if (picked != null && context.mounted && navigator.mounted) navigator.pop(picked);
    }

    Future<void> typePath() async {
      final path = await askFolderPath(context, onRouteChanged: onRouteChanged);
      if (path == null || !context.mounted) return;
      // Without the browser the typed folder is the answer; the host checks it.
      if (canBrowse) {
        await browse(path, typed: true);
      } else {
        Navigator.of(context).pop(path);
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
              SheetTitleBar(title),
              if (conn == null && source == null)
                const FeatureOffline()
              else ...[
                if (canBrowse)
                  SheetGroup(
                    title: l10n.remoteDirectoryLocations,
                    margin: margin,
                    children: [
                      for (final s in shortcuts)
                        ListPageRow(icon: s.icon, title: s.title, subtitle: s.subtitle, onTap: () => browse(s.path)),
                    ],
                  ),
                if (canBrowse && places.isNotEmpty)
                  SheetGroup(
                    title: l10n.remoteDirectoryRecent,
                    margin: margin,
                    children: [
                      for (final p in places)
                        ListPageRow(
                          icon: AppIcons.history,
                          title: folderName(p),
                          subtitle: displayPath(p, local: local),
                          onTap: () => browse(p),
                        ),
                    ],
                  ),
                SheetGroup(
                  margin: margin,
                  children: [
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

/// Only this chosen browser reports its route, including an unrelated page
/// subsequently pushed above it. Other callers keep the same navigation.
class _DirectoryPickerRoute<T> extends MaterialPageRoute<T> {
  _DirectoryPickerRoute({required super.builder, this.onRouteChanged});
  final void Function(ModalRoute<Object?> route, Route<dynamic>? nextRoute)? onRouteChanged;

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    onRouteChanged?.call(this, nextRoute);
  }
}

/// A Windows host's absolute path (C:/Users/me, C:\Users\me) and its drive root.
final _drivePath = RegExp(r'^[A-Za-z]:[\\/]');
final _driveRoot = RegExp(r'^[A-Za-z]:[\\/]$');

/// Asks for an absolute folder path, as the host writes it.
Future<String?> askFolderPath(
  BuildContext context, {
  String? confirm,
  void Function(ModalRoute<Object?> route, Route<dynamic>? nextRoute)? onRouteChanged,
}) async {
  final l10n = context.l10n;
  final path = await showTextPrompt(
    context,
    title: l10n.remoteDirectoryEnterPath,
    hint: localWorkspaceDir,
    confirm: confirm ?? l10n.remoteDirectoryGo,
    mono: true,
    onRouteChanged: onRouteChanged,
    keyboardType: TextInputType.url,
    validate: (v) => v.startsWith('/') || _drivePath.hasMatch(v) ? null : l10n.remoteDirectoryAbsolutePath,
  );
  if (path == null || _driveRoot.hasMatch(path)) return path;
  return path.length > 1 && (path.endsWith('/') || path.endsWith(r'\')) ? path.substring(0, path.length - 1) : path;
}

/// Asks for a new folder's name.
Future<String?> askFolderName(
  BuildContext context, {
  required String parentName,
  void Function(ModalRoute<Object?> route, Route<dynamic>? nextRoute)? onRouteChanged,
}) => showTextPrompt(
  context,
  title: context.l10n.remoteDirectoryNewFolder,
  caption: context.l10n.remoteDirectoryParentCaption(parentName),
  hint: context.l10n.remoteDirectoryFolderName,
  confirm: context.l10n.commonCreate,
  maxLength: 120,
  onRouteChanged: onRouteChanged,
  validate: folderNameProblem,
);

/// A breadcrumb for display.
typedef Crumb = ({String label, String path});

/// Breadcrumbs as people read them: inside the phone's storage from
/// 「手机存储」, inside the home folder from 「主目录」, else from the root.
List<Crumb> displayCrumbs(DirectoryLevel level, {required bool local}) {
  final crumbs = level.crumbs;
  final storage = local ? crumbs.indexWhere((c) => c.path == phoneStorageRoot) : -1;
  final home = crumbs.indexWhere((c) => c.path == level.home);
  final (start, label) = storage >= 0
      ? (storage, appL10n.remoteDirectoryPhoneStorage)
      : (home >= 0 ? (home, appL10n.remoteDirectoryHome) : (0, appL10n.remoteDirectoryRoot));
  return [
    for (final (i, c) in crumbs.indexed)
      if (i == start) (label: label, path: c.path) else if (i > start) (label: c.name, path: c.path),
  ];
}

/// The browser's title for [level]: its last crumb as displayed.
String levelTitle(DirectoryLevel level, {required bool local}) {
  final crumbs = displayCrumbs(level, local: local);
  return crumbs.isEmpty ? level.path : crumbs.last.label;
}

/// The full-page browser: one level of the host's folders at a time.
/// Pops with the chosen folder's path.
class DirectoryBrowserPage extends ConsumerStatefulWidget {
  const DirectoryBrowserPage({
    super.key,
    this.start,
    this.typed = false,
    this.confirmLabel,
    this.source,
    this.local,
    this.onRouteChanged,
  });

  /// Folder to open first; null opens the host's home folder.
  final String? start;
  final bool typed;
  final String? confirmLabel;

  /// Folder source; null uses the active connection's DSH directoryPicker.
  final HostDirectorySource? source;

  /// Local-host display; null reads the active connection.
  final bool? local;
  final void Function(ModalRoute<Object?> route, Route<dynamic>? nextRoute)? onRouteChanged;

  @override
  ConsumerState<DirectoryBrowserPage> createState() => _DirectoryBrowserPageState();
}

class _DirectoryBrowserPageState extends ConsumerState<DirectoryBrowserPage> {
  DirectoryLevel? _level;
  HostDirectorySource? _levelOwner;
  HostDirectorySource? _source;
  HostConnection? _sourceConnection;
  Object? _error;
  bool _busy = false;
  bool _pickingSystem = false;
  bool _showHidden = false;

  /// Folders walked through, for 「返回」 one level at a time.
  final List<String> _history = [];

  HostDirectorySource? _resolveSource() {
    if (widget.source case final fixed?) return fixed;
    final connection = ref.read(activeConnectionProvider).value;
    if (!identical(connection, _sourceConnection)) {
      _sourceConnection = connection;
      _source = dshHostDirectorySource(connection);
    }
    return _source;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_open(widget.start, record: false));
  }

  void _toast(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  bool get _unavailable =>
      _error is DshRemoteException && (_error as DshRemoteException).code == WorkspaceErrors.pickerUnavailable;

  // A direct Agent Host can have a different client from the active DSH connection.
  HostConnection? _owner(HostDirectorySource source) {
    final connection = source is AgentHostDirectorySource
        ? ref.read(agentBackendsConnectionProvider)
        : ref.read(activeConnectionProvider).value;
    return identical(connection?.client, source.client) ? connection : null;
  }

  Future<void> _pickFallback(HostDirectorySource source) async {
    if (_pickingSystem) return;
    final owner = _owner(source);
    if (owner == null) return;
    _pickingSystem = true;
    try {
      final path = owner.isThisComputer
          ? await FilePicker.getDirectoryPath(
              dialogTitle: context.l10n.remoteDirectoryPickerTitle,
              initialDirectory: widget.start,
            )
          : await askFolderPath(context, confirm: widget.confirmLabel, onRouteChanged: widget.onRouteChanged);
      if (path == null || path.isEmpty || !mounted || _owner(source) != owner) return;
      if (ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop(path);
    } catch (e) {
      if (mounted) _toast(workspaceErrorText(e));
    } finally {
      _pickingSystem = false;
    }
  }

  /// Lists [path]; keeps the current level on screen until it arrives.
  Future<void> _open(String? path, {bool record = true}) async {
    final source = _resolveSource();
    if (source == null) return setState(() => _error = const DshTransportException('not connected'));
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final level = await source.list(path);
      if (!mounted) return;
      setState(() {
        if (record && _level != null && _level!.path != level.path) _history.add(_level!.path);
        _level = level;
        _levelOwner = source;
        _error = null;
        _showHidden = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (_level == null) {
        setState(() => _error = e);
        final owner = _owner(source);
        if (_unavailable && owner != null && ModalRoute.of(context)?.isCurrent == true) {
          if (widget.typed) {
            // The host validates the typed path when creating the workspace or session.
            Navigator.of(context).pop(path);
          } else if (owner.isThisComputer) {
            unawaited(_pickFallback(source));
          }
        }
      } else {
        _toast(workspaceErrorText(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _back() async {
    if (_busy || _history.isEmpty) return;
    final previous = _history.removeLast();
    await _open(previous, record: false);
  }

  Future<void> _newFolder() async {
    final level = _level;
    final source = _levelOwner;
    if (level == null || source == null || _busy) return;
    final local = widget.local ?? ref.read(activeConnectionProvider).value?.isLocal ?? true;
    final name = await askFolderName(
      context,
      parentName: levelTitle(level, local: local),
      onRouteChanged: widget.onRouteChanged,
    );
    if (name == null || !mounted || _resolveSource() != source) return;
    setState(() => _busy = true);
    final String created;
    try {
      created = await source.createDirectory(level.path, name);
    } catch (e) {
      if (!mounted || _resolveSource() != source) return;
      final unsupported =
          source is DshHostDirectorySource &&
          source.client.isOptionalEndpointAbsent(e, 'directoryPicker/createDirectory');
      _toast(
        unsupported
            ? context.l10n.remoteWorkspaceErrUnsupported
            : workspaceErrorText(e, fallback: context.l10n.remoteDirectoryErrCreate),
      );
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _resolveSource() == source) await _open(created);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final conn = ref.watch(activeConnectionProvider).value;
    final local = widget.local ?? conn?.isLocal ?? true;
    final source = _resolveSource();
    final level = _level;
    final title = level == null ? l10n.remoteDirectoryPickerTitle : levelTitle(level, local: local);
    final confirmLabel = widget.confirmLabel ?? l10n.remoteDirectoryChoose;
    final canCreate =
        source != null &&
        level != null &&
        source == _levelOwner &&
        source.canCreate &&
        (source is AgentHostDirectorySource || conn?.kind != HostKind.relay || level.canCreateDirectory);

    final Widget body;
    if (level == null && _error != null) {
      final system = source != null && _owner(source)?.isThisComputer == true;
      body = FeatureMessage(
        icon: AppIcons.noFolder,
        title: workspaceErrorText(_error!),
        action: _unavailable && source != null
            ? (
                system ? l10n.remoteDirectorySystemPicker : l10n.remoteDirectoryEnterPath,
                () => unawaited(_pickFallback(source)),
              )
            : (l10n.commonRetry, () => _open(widget.start, record: false)),
      );
    } else if (level == null) {
      body = const QuietSpinner();
    } else {
      body = _LevelList(
        level: level,
        local: local,
        showHidden: _showHidden,
        onOpen: (path) => unawaited(_open(path)),
        onToggleHidden: () => setState(() => _showHidden = !_showHidden),
      );
    }

    final page = AppPage(
      // A new level starts at the top, its rows rising in again.
      key: ValueKey(level?.path),
      title: title,
      actions: [
        if (canCreate)
          GlassIconButton(
            icon: AppIcons.newFolder,
            tooltip: l10n.remoteDirectoryNewFolder,
            onPressed: _busy ? null : _newFolder,
          ),
      ],
      slivers: [
        SliverList.list(
          children: [
            if (level != null)
              BreadcrumbRow(
                crumbs: displayCrumbs(level, local: local),
                onTap: (path) {
                  if (path != level.path) unawaited(_open(path));
                },
              ),
            body,
            const SizedBox(height: FormBottomBar.height),
          ],
        ),
      ],
    );

    return PopScope(
      canPop: _history.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: Stack(
        children: [
          page,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FormBottomBar(
              child: FilledButton(
                onPressed: level == null || _busy ? null : () => Navigator.of(context).pop(level.path),
                child: Text(
                  level == null ? confirmLabel : l10n.remoteDirectoryConfirmFolder(confirmLabel, title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LevelList extends StatelessWidget {
  const _LevelList({
    required this.level,
    required this.local,
    required this.showHidden,
    required this.onOpen,
    required this.onToggleHidden,
  });

  final DirectoryLevel level;
  final bool local;
  final bool showHidden;
  final ValueChanged<String> onOpen;
  final VoidCallback onToggleHidden;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hidden = level.entries.where((e) => e.hidden).length;
    final shown = [
      for (final e in level.entries)
        if (showHidden || !e.hidden) e,
    ];
    final colors = DshColors.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shown.isEmpty)
          FeatureMessage(icon: AppIcons.folderOpen, title: l10n.remoteDirectoryNoSubfolders)
        else
          ListPageCard(
            children: [
              for (final (i, e) in shown.indexed)
                FadeSlideIn(
                  index: i,
                  child: ListPageRow(
                    icon: AppIcons.folder,
                    iconColor: e.hidden ? colors.textTertiary : null,
                    title: e.name,
                    onTap: () => onOpen(e.path),
                  ),
                ),
            ],
          ),
        if (hidden > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: TextButton(
                onPressed: onToggleHidden,
                style: TextButton.styleFrom(
                  foregroundColor: colors.textTertiary,
                  textStyle: theme.textTheme.bodySmall,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(showHidden ? l10n.remoteDirectoryHideHidden : l10n.remoteDirectoryShowHidden(hidden)),
              ),
            ),
          ),
        if (level.truncated) FeatureNote(l10n.remoteDirectoryTruncated),
      ],
    );
  }
}
