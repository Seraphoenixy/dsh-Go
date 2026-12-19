// External agents pick a working folder without a DSH engine: the sheet is
// backed by AgentFolderPrefs, not the DSH workspace registry.

import 'dart:convert';

import 'package:dsh_app/state/agent_folder_state.dart';
import 'package:dsh_app/state/agent_backends_scan_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/workspace/agent_folder_sheet.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';
import '../workspace/support.dart';

class _AgentSshHost extends ActiveHostController {
  @override
  HostRef build() => HostRef.ssh('agents-only');
}

class _Launcher extends StatelessWidget {
  const _Launcher();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(onPressed: () => showAgentFolderSheet(context), child: const Text('open')),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'agent_folder.ssh.agents-only': jsonEncode({
        'selected': '/srv/current',
        'recent': ['/srv/current', '/srv/old'],
      }),
    });
  });

  testWidgets('working folder sheet edits AgentFolderPrefs without a DSH engine', (tester) async {
    usePhoneSurface(tester);
    final host = FakeWorkspaceHost();
    final connection = HostConnection(
      client: DshClient.withCarrier(host),
      label: '电脑',
      isLocal: false,
      kind: HostKind.ssh,
      hostId: 'agents-only',
      hasDsh: false,
    );
    await tester.pumpWidget(
      goldenApp(
        home: const _Launcher(),
        brightness: Brightness.light,
        overrides: [
          activeHostProvider.overrideWith(_AgentSshHost.new),
          activeConnectionProvider.overrideWithValue(const AsyncData(null)),
          agentBackendsConnectionProvider.overrideWithValue(connection),
        ],
      ),
    );
    final container = ProviderScope.containerOf(tester.element(find.byType(_Launcher)));
    for (var i = 0; i < 8 && !container.read(agentFolderPrefsProvider).loaded; i++) {
      await tester.pump();
    }
    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(find.text('工作目录'), findsOneWidget);
    expect(find.text('添加工作区'), findsNothing);
    expect(find.text('管理工作区'), findsNothing);
    expect(find.text('old'), findsOneWidget);
    expect(find.text('输入路径'), findsOneWidget);

    await tester.tap(find.text('old'));
    await _settle(tester);
    expect(container.read(agentFolderPrefsProvider).selected, '/srv/old');
    expect(container.read(agentFolderPrefsProvider).recent, ['/srv/old', '/srv/current']);

    await tester.tap(find.text('open'));
    await _settle(tester);
    await tester.tap(find.text('主机默认目录'));
    await _settle(tester);
    expect(container.read(agentFolderPrefsProvider).selected, isNull);
  });
}
