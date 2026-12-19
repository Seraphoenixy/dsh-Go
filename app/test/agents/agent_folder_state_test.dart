// External-agent working folders: persisted per host, independent of DSH's
// workspace registry and available when no DSH connection exists.

import 'dart:convert';

import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/agent_folder_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SshHost extends ActiveHostController {
  @override
  HostRef build() => HostRef.ssh('agents-only');
}

Future<void> _load(ProviderContainer container) async {
  final sub = container.listen(agentFolderPrefsProvider, (_, _) {});
  addTearDown(sub.close);
  for (var i = 0; i < 8 && !container.read(agentFolderPrefsProvider).loaded; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(container.read(agentFolderPrefsProvider).loaded, isTrue);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('selected folder drives new agent chats without any DSH connection', () async {
    final container = ProviderContainer(
      overrides: [
        activeHostProvider.overrideWith(_SshHost.new),
        activeConnectionProvider.overrideWithValue(const AsyncData(null)),
      ],
    );
    addTearDown(container.dispose);
    await _load(container);

    final notifier = container.read(agentFolderPrefsProvider.notifier);
    await notifier.select('/srv/agent');
    expect(container.read(agentFolderPrefsProvider).selected, '/srv/agent');
    expect(container.read(agentFolderPrefsProvider).recent, ['/srv/agent']);
    expect(container.read(agentNewChatCwdProvider), '/srv/agent');
    expect(container.read(workspacesProvider).status, WorkspacesStatus.offline);

    final stored = jsonDecode((await SharedPreferences.getInstance())
        .getString(AgentFolderController.keyFor(const HostRef.ssh('agents-only')))!) as Map;
    expect(stored['selected'], '/srv/agent');
    expect(stored['recent'], ['/srv/agent']);
  });

  test('recents deduplicate, cap their length, and survive clearing the selection', () async {
    final container = ProviderContainer(
      overrides: [
        activeHostProvider.overrideWith(_SshHost.new),
        activeConnectionProvider.overrideWithValue(const AsyncData(null)),
      ],
    );
    addTearDown(container.dispose);
    await _load(container);
    final notifier = container.read(agentFolderPrefsProvider.notifier);

    for (var i = 0; i < 8; i++) {
      await notifier.select('/srv/p$i');
    }
    await notifier.select('/srv/p3');
    var prefs = container.read(agentFolderPrefsProvider);
    expect(prefs.recent, ['/srv/p3', '/srv/p7', '/srv/p6', '/srv/p5', '/srv/p4', '/srv/p2']);
    expect(prefs.recent, hasLength(AgentFolderPrefs.maxRecent));

    await notifier.select(null);
    prefs = container.read(agentFolderPrefsProvider);
    expect(prefs.selected, isNull);
    expect(prefs.recent, hasLength(AgentFolderPrefs.maxRecent));
    expect(container.read(agentNewChatCwdProvider), isNull);
  });
}
