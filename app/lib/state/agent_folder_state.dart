import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hosts_state.dart';

/// This phone's external-agent working folders per host. Paths only: DSH
/// workspaces keep their own registry and are not involved.
class AgentFolderPrefs {
  const AgentFolderPrefs({this.loaded = false, this.selected, this.recent = const []});

  factory AgentFolderPrefs.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    final selected = map['selected'];
    final recent = map['recent'];
    return AgentFolderPrefs(
      loaded: true,
      selected: selected is String && selected.trim().isNotEmpty ? selected : null,
      recent: recent is List ? recent.whereType<String>().where((p) => p.trim().isNotEmpty).toList() : const [],
    );
  }

  final bool loaded;

  /// The folder a new external-agent session starts in; null uses the Host's default.
  final String? selected;

  /// Folders picked recently, newest first.
  final List<String> recent;

  static const maxRecent = 6;

  Map<String, Object?> toJson() => {'selected': ?selected, 'recent': recent};

  AgentFolderPrefs copyWith({String? Function()? selected, List<String>? recent}) => AgentFolderPrefs(
    loaded: loaded,
    selected: selected == null ? this.selected : selected(),
    recent: recent ?? this.recent,
  );
}

/// [AgentFolderPrefs] of the active host, in shared preferences.
class AgentFolderController extends Notifier<AgentFolderPrefs> {
  String _key = '';

  static String keyFor(HostRef host) => 'agent_folder.${host.kind.name}.${host.id}';

  @override
  AgentFolderPrefs build() {
    final key = keyFor(ref.watch(activeHostProvider));
    _key = key;
    unawaited(_load(key));
    return const AgentFolderPrefs();
  }

  Future<void> _load(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      final restored = raw == null ? const AgentFolderPrefs(loaded: true) : AgentFolderPrefs.fromJson(jsonDecode(raw));
      if (!ref.mounted || _key != key || state.loaded) return;
      state = restored;
    } catch (_) {
      if (ref.mounted && _key == key && !state.loaded) state = const AgentFolderPrefs(loaded: true);
    }
  }

  Future<void> _save(AgentFolderPrefs next) async {
    final key = _key;
    state = AgentFolderPrefs(loaded: true, selected: next.selected, recent: next.recent);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(next.toJson()));
    } catch (_) {
      // Kept in memory for this run.
    }
  }

  /// Chooses [path] for new agent sessions; null uses the Host's default.
  Future<void> select(String? path) {
    final clean = path?.trim();
    if (clean == null || clean.isEmpty) {
      return _save(state.copyWith(selected: () => null));
    }
    return _save(
      state.copyWith(
        selected: () => clean,
        recent: [
          clean,
          for (final p in state.recent)
            if (p != clean) p,
        ].take(AgentFolderPrefs.maxRecent).toList(),
      ),
    );
  }
}

final agentFolderPrefsProvider = NotifierProvider<AgentFolderController, AgentFolderPrefs>(
  AgentFolderController.new,
);
