// Folder browsing for external agents resolves through host capabilities,
// not through DSH workspace availability.

import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/host_directory_source.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SshHost extends ActiveHostController {
  @override
  HostRef build() => HostRef.ssh('agents-only');
}

HostConnection _agentsOnlyConnection() => HostConnection(
  client: DshClient(DshConnection(Uri(scheme: 'http', host: '127.0.0.1', port: 1))),
  label: '电脑',
  isLocal: false,
  kind: HostKind.ssh,
  hostId: 'agents-only',
  hasDsh: false,
);

void main() {
  test('agent-host directory capability wins without DSH', () async {
    final container = ProviderContainer(
      overrides: [
        activeHostProvider.overrideWith(_SshHost.new),
        activeConnectionProvider.overrideWithValue(const AsyncData(null)),
        agentBackendsConnectionProvider.overrideWithValue(_agentsOnlyConnection()),
        agentBackendsProvider.overrideWith(
          (ref) async => const AgentBackendsSnapshot(backends: [], live: [], directories: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(agentDirectorySourceProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(agentBackendsProvider.future);
    final source = container.read(agentDirectorySourceProvider);
    expect(source, isA<AgentHostDirectorySource>());
    expect(source!.canBrowse, isTrue);
    expect(source.canCreate, isTrue);
  });

  test('old host without directory capability falls back to no browser', () async {
    final container = ProviderContainer(
      overrides: [
        activeHostProvider.overrideWith(_SshHost.new),
        activeConnectionProvider.overrideWithValue(const AsyncData(null)),
        agentBackendsConnectionProvider.overrideWithValue(_agentsOnlyConnection()),
        agentBackendsProvider.overrideWith(
          (ref) async => const AgentBackendsSnapshot(backends: [], live: []),
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(agentDirectorySourceProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(agentBackendsProvider.future);
    expect(container.read(agentDirectorySourceProvider), isNull);
  });
}
