/// Host directory listing shared by DSH's `directoryPicker/*` and the
/// agent-host's `/dsh-go/v1/agent-backends/directories` endpoint.
library;

import 'json.dart';

/// One folder row of a [DirectoryLevel]: a child or a breadcrumb ancestor.
class DirectoryEntry {
  const DirectoryEntry({required this.name, required this.path, this.hidden = false});

  factory DirectoryEntry.fromJson(Object? json) {
    final map = asMapOrEmpty(json);
    return DirectoryEntry(
      name: asString(map['name']) ?? '',
      path: asString(map['path']) ?? '',
      hidden: map['hidden'] == true,
    );
  }

  /// Base name (a root crumb carries its full path, e.g. `/`).
  final String name;

  /// Absolute Host path; clients never join segments themselves.
  final String path;

  /// Dot-prefixed on POSIX; the client decides whether to show it.
  final bool hidden;
}

/// One directory level: the folder, its ancestry and its child folders.
class DirectoryLevel {
  const DirectoryLevel({
    required this.path,
    required this.home,
    required this.crumbs,
    required this.entries,
    this.truncated = false,
    this.canCreateDirectory = false,
  });

  factory DirectoryLevel.fromJson(Object? json) {
    final map = asMapOrEmpty(json);
    final path = asString(map['path']) ?? '';
    final crumbs = asListOrEmpty(map['crumbs']).map(DirectoryEntry.fromJson).toList(growable: false);
    return DirectoryLevel(
      path: path,
      home: asString(map['home']) ?? '',
      crumbs: crumbs.isEmpty && path.isNotEmpty ? [DirectoryEntry(name: path, path: path)] : crumbs,
      entries: asListOrEmpty(map['entries']).map(DirectoryEntry.fromJson).toList(growable: false),
      truncated: map['truncated'] == true,
      canCreateDirectory: map['canCreateDirectory'] == true,
    );
  }

  final String path;

  /// The Host account's home directory.
  final String home;

  /// Root → this folder inclusive; each crumb is a jump target.
  final List<DirectoryEntry> crumbs;
  final List<DirectoryEntry> entries;

  /// The Host cut [entries] at its bound (1,000 by default).
  final bool truncated;

  /// DSH Remote grants creation per listing. Older plugins omit this flag.
  final bool canCreateDirectory;

  /// The folder's own name (its last crumb).
  String get name => crumbs.isEmpty ? path : crumbs.last.name;

  /// The parent folder, or null at the filesystem root.
  DirectoryEntry? get parent => crumbs.length < 2 ? null : crumbs[crumbs.length - 2];
}
