// Host folder browsing abstraction: DSH's directoryPicker and the external
// agent host's /agent-backends/directories endpoint share DirectoryLevel.

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'agent_backend_state.dart' show agentBackendsProvider;
import 'agent_backends_scan_state.dart' show agentBackendsConnectionProvider;
import 'connection_state.dart';

abstract interface class HostDirectorySource {
  DshClient get client;
  bool get canBrowse;
  bool get canCreate;
  Future<DirectoryLevel> list([String? path]);
  Future<String> createDirectory(String parent, String name);
}

class DshHostDirectorySource implements HostDirectorySource {
  DshHostDirectorySource(this.client);

  @override
  final DshClient client;

  @override
  bool get canBrowse => client.canBrowseDirectories;

  @override
  bool get canCreate => client.canCreateDirectories;

  @override
  Future<DirectoryLevel> list([String? path]) => client.browseDirectory(path);

  @override
  Future<String> createDirectory(String parent, String name) => client.createDirectory(parent, name);
}

class AgentHostDirectorySource implements HostDirectorySource {
  AgentHostDirectorySource(this.client);

  @override
  final DshClient client;

  @override
  bool get canBrowse => true;

  @override
  bool get canCreate => true;

  @override
  Future<DirectoryLevel> list([String? path]) => client.hostDirectory(path);

  @override
  Future<String> createDirectory(String parent, String name) => client.createHostDirectory(parent, name);
}

/// DSH directory browsing for hosts whose engine serves it.
HostDirectorySource? dshHostDirectorySource(HostConnection? connection) {
  if (connection == null || !connection.hasDsh) return null;
  final client = connection.client;
  return client.canBrowseDirectories ? DshHostDirectorySource(client) : null;
}

/// Folder source for external agents' working-folder picker. Independent of
/// DSH: prefer the agent host's endpoint, fall back to DSH's picker when the
/// host has a DSH engine, else null (typed path and recents only).
final agentDirectorySourceProvider = Provider.autoDispose<HostDirectorySource?>((ref) {
  final connection = ref.watch(agentBackendsConnectionProvider);
  if (connection == null || !connection.client.canReachAgentBackends) return null;
  final directories = ref.watch(agentBackendsProvider.select((s) => s.value?.directories == true));
  if (directories) return AgentHostDirectorySource(connection.client);
  final active = ref.watch(activeConnectionProvider).value;
  return dshHostDirectorySource(active);
});
