// Desktop agent switching UX, acp:dsh deduplication, AgentsPage 1-click switch,
// and AgentSessionDrawerList stuck-skeleton recovery.

import 'dart:async';

import 'package:dsh_app/desktop/dsh_presence.dart';
import 'package:dsh_app/desktop/ui/desktop_layout_state.dart';
import 'package:dsh_app/desktop/ui/desktop_sidebar.dart';
import 'package:dsh_app/desktop/ui/first_run.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/agent_folder_state.dart';
import 'package:dsh_app/state/agent_known_state.dart';
import 'package:dsh_app/state/agent_live_state.dart';
import 'package:dsh_app/state/agent_settings_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/model_channels_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/common/status_dot.dart';
import 'package:dsh_app/ui/chat/agent/agent_history_sheet.dart';
import 'package:dsh_app/ui/remote/agent_settings_page.dart';
import 'package:dsh_app/ui/remote/agents_page.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_app/ui/shell/drawer/agent_session_list.dart';
import 'package:dsh_app/ui/shell/drawer/agent_workspaces.dart';
import 'package:dsh_app/ui/shell/drawer/drawer_filter_bar.dart';
import 'package:dsh_app/ui/shell/session_search_page.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/harness.dart';
import '../shell/adaptive/support.dart';
import 'support.dart';

const _allInstalledWithAcpDsh = [
  AgentBackendInfo(id: 'acp:dsh', label: 'DSH', acp: true, installed: true, auth: 'ok', version: '0.3.0-rc.1'),
  AgentBackendInfo(id: 'claude', label: 'Claude Code', acp: false, installed: true, auth: 'ok', version: '2.1.346'),
  AgentBackendInfo(id: 'codex', label: 'Codex', acp: false, installed: true, auth: 'ok', version: '0.177.4'),
  AgentBackendInfo(id: 'acp:agy', label: 'Antigravity', acp: true, installed: true, auth: 'ok', version: '1.4.0'),
];

const _knownWithAcpDsh = [
  KnownAgent(id: 'acp:dsh', label: 'DSH'),
  KnownAgent(id: 'claude', label: 'Claude Code'),
  KnownAgent(id: 'codex', label: 'Codex'),
  KnownAgent(id: 'acp:agy', label: 'Antigravity'),
];

class _SessionCarrier extends DshCarrier {
  _SessionCarrier(this.onSessions);

  final Future<List<Map<String, Object?>>> Function(int attempt, String backend, String? cwd) onSessions;
  int attempts = 0;
  final deletions = <Map<String, Object?>>[];
  final deleted = <String>{};
  bool refuseDelete = false;

  @override
  String get kind => 'fake-agent-sessions';

  @override
  DshTracer? get tracer => null;

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    final request = args['request'] as Map<String, Object?>?;
    if (request?['op'] == 'delete-session') {
      deletions.add(request!);
      if (refuseDelete) return const RpcOk({'ok': false, 'error': {'code': 'busy', 'message': 'busy'}});
      deleted.add(request['sessionId'] as String);
      return RpcOk({'ok': true, 'result': {'deleted': request['sessionId']}});
    }
    if (request?['op'] == 'sessions') {
      final attempt = ++attempts;
      final removed = {...deleted};
      final rows = await onSessions(attempt, request!['backend'] as String, request['cwd'] as String?);
      return RpcOk({'ok': true, 'result': {'sessions': rows.where((r) => !removed.contains(r['id'])).toList()}});
    }
    return const RpcOk({'ok': true, 'result': {}});
  }

  @override
  Future<DshMuxLink> openLink(MuxOptions options) => Completer<DshMuxLink>().future;

  @override
  Future<void> close() async {}
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<ProviderContainer> _pumpDesktop(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  DesktopLayout layout = const DesktopLayout(loaded: true, sidebarWidth: 256),
  bool firstRunDone = true,
  List<AgentBackendInfo> agents = _allInstalledWithAcpDsh,
  List<KnownAgent> knownAgents = _knownWithAcpDsh,
  List<AgentLiveSession> liveAgents = const [],
  DshPresence? dsh = sampleDsh,
  List<Override> extra = const [],
}) async {
  useDesktop(tester, size);
  mockClipboard(tester);
  await tester.pumpWidget(
    desktopApp(
      overrides: [
        ...desktopOverrides(
          layout: layout,
          firstRunDone: firstRunDone,
          agents: agents,
          knownAgents: knownAgents,
          liveAgents: liveAgents,
          dsh: dsh,
        ),
        ...extra,
      ],
    ),
  );
  await _settle(tester);
  return ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
}

void main() {
  setUpAll(loadDesktopFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    freezeClocks();
  });
  tearDown(thawClocks);

  testWidgets('desktop sidebar dedupes acp:dsh and switches agents in 1 click at 256px', (tester) async {
    final container = await _pumpDesktop(
      tester,
      liveAgents: const [
        AgentLiveSession(key: 'claude/c1', backendId: 'claude', sessionId: 'c1', cwd: '/work', status: 'running'),
      ],
    );

    final switcher = find.byType(DesktopAgentSwitcher);
    expect(switcher, findsOneWidget);
    // DSH must appear exactly once even though acp:dsh is present alongside native DSH.
    expect(find.descendant(of: switcher, matching: find.text('DSH')), findsOneWidget);
    expect(find.descendant(of: switcher, matching: find.text('Claude Code')), findsOneWidget);
    expect(find.descendant(of: switcher, matching: find.text('Codex')), findsOneWidget);
    expect(find.descendant(of: switcher, matching: find.text('Antigravity')), findsOneWidget);
    // Running agent shows a live StatusDot inside its pill.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('desktop-agent-pill-claude')),
        matching: find.byType(StatusDot),
      ),
      findsOneWidget,
    );
    // All pills stay strictly inside the 256px sidebar with zero overflow.
    final sidebarRight = tester.getBottomRight(find.byType(DesktopSidebar)).dx;
    expect(tester.getBottomRight(find.byKey(const ValueKey('desktop-agent-pill-acp:agy'))).dx, lessThanOrEqualTo(sidebarRight));
    expect(find.byType(DrawerFilterBar), findsOneWidget);

    // Move to 蜂巢, then click Antigravity: switches backend to acp:agy and jumps to 对话.
    container.read(desktopSectionProvider.notifier).show(DesktopSection.hive);
    await _settle(tester);
    expect(container.read(desktopSectionProvider), DesktopSection.hive);

    await tester.tap(find.byKey(const ValueKey('desktop-agent-pill-acp:agy')));
    await _settle(tester);
    expect(container.read(agentBackendChoiceProvider), 'acp:agy');
    expect(container.read(desktopSectionProvider), DesktopSection.chat);
    // External agents do not use DSH's filter bar.
    expect(find.byType(DrawerFilterBar), findsNothing);

    // Clicking the already-selected Antigravity pill while on 蜂巢 still jumps back to 对话.
    container.read(desktopSectionProvider.notifier).show(DesktopSection.hive);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('desktop-agent-pill-acp:agy')));
    await _settle(tester);
    expect(container.read(agentBackendChoiceProvider), 'acp:agy');
    expect(container.read(desktopSectionProvider), DesktopSection.chat);

    // Clicking DSH switches back to native DSH (null) and restores DSH filters.
    container.read(desktopSectionProvider.notifier).show(DesktopSection.devices);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('desktop-agent-pill-dsh')));
    await _settle(tester);
    expect(container.read(agentBackendChoiceProvider), isNull);
    expect(container.read(desktopSectionProvider), DesktopSection.chat);
    expect(find.byType(DrawerFilterBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop sidebar populates from agentBackendsProvider on startup without visiting AgentsPage', (
    tester,
  ) async {
    await _pumpDesktop(tester, knownAgents: const []);

    final switcher = find.byType(DesktopAgentSwitcher);
    expect(find.descendant(of: switcher, matching: find.text('DSH')), findsOneWidget);
    expect(find.descendant(of: switcher, matching: find.text('Claude Code')), findsOneWidget);
    expect(find.descendant(of: switcher, matching: find.text('Antigravity')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'active host without native DSH routes single DSH entry to acp:dsh even when local DSH is installed',
    (tester) async {
      useDesktop(tester, const Size(1000, 700));
      final noDshConn = HostConnection(
        client: fakeConnection.client,
        isLocal: false,
        kind: HostKind.computer,
        hasDsh: false,
      );
      var switcherShown = 0;
      var pageShown = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeConnectionProvider.overrideWithValue(AsyncData<HostConnection?>(noDshConn)),
            // Local computer has DSH installed, but the active connection has hasDsh: false.
            dshPresenceProvider.overrideWith(() => FakeDsh(sampleDsh)),
            knownAgentsProvider.overrideWith(() => _FixedKnown(_knownWithAcpDsh)),
            agentBackendsProvider.overrideWith(
              (ref) async => const AgentBackendsSnapshot(backends: _allInstalledWithAcpDsh, live: []),
            ),
            agentLiveProvider.overrideWith((ref) async => const []),
            agentHostSettingsProvider.overrideWith((ref) async => null),
            modelChannelsProvider.overrideWith((ref) async => null),
          ],
          child: MaterialApp(
            theme: testTheme(Brightness.light),
            locale: AppLocale.zhCN,
            supportedLocales: AppLocale.supported,
            localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
            home: Scaffold(
              body: Row(
                children: [
                  SizedBox(
                    width: 256,
                    child: DesktopAgentSwitcher(onChatShown: () => switcherShown++),
                  ),
                  Expanded(child: AgentsPage(onSelected: () => pageShown++)),
                ],
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
      final switcher = find.byType(DesktopAgentSwitcher);
      final page = find.byType(AgentsPage);
      expect(find.descendant(of: switcher, matching: find.text('DSH')), findsOneWidget);
      expect(find.descendant(of: page, matching: find.text('DSH')), findsOneWidget);
      // Native DSH quick-switch key must NOT appear when the active host has hasDsh: false.
      expect(find.byKey(const ValueKey('agent-use-dsh')), findsNothing);
      expect(find.byKey(const ValueKey('agent-use-acp:dsh')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('desktop-agent-pill-acp:dsh')));
      await _settle(tester);
      expect(container.read(agentBackendChoiceProvider), 'acp:dsh');
      expect(switcherShown, 1);

      // Switch to Claude via AgentsPage, then back to DSH via AgentsPage's acp:dsh quick-switch.
      await tester.tap(find.byKey(const ValueKey('agent-use-claude')));
      await _settle(tester);
      expect(container.read(agentBackendChoiceProvider), 'claude');
      expect(pageShown, 1);

      await tester.tap(find.byKey(const ValueKey('agent-use-acp:dsh')));
      await _settle(tester);
      expect(container.read(agentBackendChoiceProvider), 'acp:dsh');
      expect(pageShown, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('AgentsPage dedupes acp:dsh, switches in 1 click without drilling in, and row tap opens settings', (
    tester,
  ) async {
    final container = await _pumpDesktop(
      tester,
      extra: [agentApiKeysProvider.overrideWith((ref, id) async => null)],
    );
    container.read(desktopSectionProvider.notifier).show(DesktopSection.agents);
    await _settle(tester);

    final page = find.byType(AgentsPage);
    expect(page, findsOneWidget);
    // Native DSH row is shown once; duplicate acp:dsh row is filtered out.
    expect(find.descendant(of: page, matching: find.text('DSH')), findsOneWidget);

    // 1-click quick-switch on Antigravity switches backend and jumps straight to chat without opening AgentSettingsPage.
    await tester.tap(find.byKey(const ValueKey('agent-use-acp:agy')));
    await _settle(tester);
    expect(container.read(agentBackendChoiceProvider), 'acp:agy');
    expect(container.read(desktopSectionProvider), DesktopSection.chat);
    expect(find.byType(AgentSettingsPage), findsNothing);

    // Return to AgentsPage: DSH row now offers 1-click switch back to DSH.
    container.read(desktopSectionProvider.notifier).show(DesktopSection.agents);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('agent-use-dsh')));
    await _settle(tester);
    expect(container.read(agentBackendChoiceProvider), isNull);
    expect(container.read(desktopSectionProvider), DesktopSection.chat);

    // Tapping a row body still opens AgentSettingsPage.
    container.read(desktopSectionProvider.notifier).show(DesktopSection.agents);
    await _settle(tester);
    await tester.tap(find.descendant(of: page, matching: find.text('Claude Code')));
    await _settle(tester);
    expect(find.byType(AgentSettingsPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DesktopFirstRun filters duplicate acp:dsh when native DSH is installed', (tester) async {
    await _pumpDesktop(tester, firstRunDone: false);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(DesktopFirstRun), findsOneWidget);
    expect(find.descendant(of: find.byType(DesktopFirstRun), matching: find.text('DSH')), findsOneWidget);
    expect(find.descendant(of: find.byType(DesktopFirstRun), matching: find.text('Claude Code')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final backend in ['claude', 'codex', 'acp:agy']) {
    testWidgets('$backend refreshes native desktop history on focus without starting ACP', (tester) async {
      final carrier = _SessionCarrier((attempt, id, cwd) async => [
        {'id': 'native', 'title': 'Desktop $attempt', 'cwd': cwd},
      ]);
      final client = DshClient.withCarrier(carrier);
      addTearDown(client.close);
      final conn = HostConnection(client: client, isLocal: false, kind: HostKind.computer, hostId: 'this');
      final container = ProviderContainer(overrides: [
        activeHostProvider.overrideWith(() => _FixedHost(HostRef.thisComputer)),
        agentBackendsConnectionProvider.overrideWithValue(conn),
        activeAgentBackendProvider.overrideWithValue(backend),
      ]);
      addTearDown(container.dispose);
      final provider = agentSessionsProvider(r'D:\projects\test');
      final list = container.listen(provider, (_, _) {});
      addTearDown(list.close);
      await container.read(provider.notifier).refresh();
      expect(list.read().sessions.single.title, 'Desktop 1');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(list.read().sessions.single.title, backend == 'acp:agy' ? 'Desktop 1' : 'Desktop 2');
    });
  }

  test('workspace identity preserves host paths and distinguishes same-name folders and unknown locations', () {
    AgentSessionRow row(String path) => (
      session: AgentSessionSummary(id: path, title: 'same', cwd: path),
      running: false,
      current: false,
    );
    final groups = agentWorkspaces([
      row(r'D:\work\repo'),
      row('/a/repo'),
      row('d:/WORK/Repo/'),
      row('/A/repo/'),
      row('/'),
      row(''),
    ]);
    expect(groups.map((group) => group.path), [r'D:\work\repo', '/a/repo', '/A/repo/', '/', '']);
    expect(groups.first.rows.length, 2);
    expect(groups.first.label, r'D:\work\repo');
    expect(groups[1].label, '/a/repo');
  });

  for (final backend in ['claude', 'codex']) {
    testWidgets('$backend shows other workspaces with a saved folder and creates in the chosen workspace', (tester) async {
      final requests = <String?>[];
      final carrier = _SessionCarrier((attempt, id, cwd) async {
        requests.add(cwd);
        return [
          {'id': 'dsh', 'cwd': 'd:/projects/alpha/', 'title': 'DSH Go chat', 'updatedAt': 1},
          {'id': 'desktop', 'cwd': r'D:\projects\Alpha', 'title': 'Desktop chat', 'updatedAt': 3},
          {'id': 'previous', 'cwd': r'D:\projects\Beta', 'title': 'Older chat', 'updatedAt': 2},
        ];
      });
      final client = DshClient.withCarrier(carrier);
      addTearDown(client.close);
      final host = HostRef.computer('shared-$backend');
      final conn = HostConnection(client: client, isLocal: false, kind: HostKind.computer, hostId: host.id);
      final container = ProviderContainer(
        overrides: [
          activeHostProvider.overrideWith(() => _FixedHost(host)),
          activeAgentBackendProvider.overrideWithValue(backend),
          agentBackendsConnectionProvider.overrideWithValue(conn),
          agentBackendsProvider.overrideWith((ref) async => const AgentBackendsSnapshot(backends: _allInstalledWithAcpDsh, live: [])),
        ],
      );
      addTearDown(container.dispose);
      await container.read(agentFolderPrefsProvider.notifier).select(r'D:\projects\Beta');
      var closed = 0;
      Widget app(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: testTheme(Brightness.light),
          locale: AppLocale.zhCN,
          supportedLocales: AppLocale.supported,
          localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
          home: Scaffold(body: SizedBox(width: 256, child: child)),
        ),
      );
      await tester.pumpWidget(app(AgentSessionDrawerList(onClose: () => closed++)));
      await _settle(tester);
      expect(requests, [null]);
      expect(find.byType(AgentWorkspaceHeader), findsNWidgets(2));
      expect(find.byType(AgentSessionTile), findsNWidgets(3));
      expect(tester.getTopLeft(find.text('Desktop chat')).dy, lessThan(tester.getTopLeft(find.text('DSH Go chat')).dy));
      await tester.tap(find.text('Alpha'));
      await tester.pump();
      expect(find.text('Desktop chat'), findsNothing);
      expect(find.text('Older chat'), findsOneWidget);
      await tester.tap(find.byTooltip('在这里新建对话').first);
      await tester.pump();
      expect(container.read(agentNewChatCwdProvider), r'D:\projects\Alpha');
      expect(container.read(agentFolderPrefsProvider).selected, r'D:\projects\Beta');
      expect(closed, 1);
      expect(find.byType(AgentSessionTile), findsNWidgets(3));
      AgentSessionSummary? picked;
      await tester.pumpWidget(app(AgentHistorySheet(label: backend, onPick: (row) => picked = row)));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'beta');
      await tester.pump();
      expect(find.text('Desktop chat'), findsNothing);
      await tester.tap(find.text('Older chat'));
      expect((picked?.id, picked?.cwd), ('previous', r'D:\projects\Beta'));
      expect(requests.every((cwd) => cwd == null), isTrue);
    });
  }

  testWidgets('Desktop removal clears a selected chat on focus without reinserting it or deleting its transcript', (tester) async {
    const row = {'id': 'gone', 'title': 'Previous', 'cwd': '/native'};
    final carrier = _SessionCarrier((attempt, _, _) async => attempt == 1 ? [row] : []);
    final client = DshClient.withCarrier(carrier);
    addTearDown(client.close);
    final container = ProviderContainer(overrides: [
      activeHostProvider.overrideWith(() => _FixedHost(const HostRef.computer('external-remove'))),
      activeAgentBackendProvider.overrideWithValue('claude'),
      agentChatProvider.overrideWith(_SelectedNativeChat.new),
      agentBackendsConnectionProvider.overrideWithValue(
        HostConnection(client: client, isLocal: false, kind: HostKind.computer, hostId: 'external-remove'),
      ),
      agentBackendsProvider.overrideWith((ref) async => const AgentBackendsSnapshot(backends: _allInstalledWithAcpDsh, live: [])),
    ]);
    addTearDown(container.dispose);
    final rows = container.listen(agentSessionRowsProvider(null), (_, _) {});
    addTearDown(rows.close);
    expect(rows.read(), isEmpty);
    await container.read(agentSessionsProvider(null).notifier).refresh();
    expect(rows.read().single.current, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(rows.read(), isEmpty);
    expect(container.read(agentChatProvider).sessionId, isNull);
    expect(carrier.deletions, isEmpty);
    await tester.pump(Duration.zero);
  });

  testWidgets('native deletion confirms once, keeps refused rows and ignores stale in-flight lists', (tester) async {
    final stale = Completer<List<Map<String, Object?>>>();
    const rows = [{'id': 'selected', 'title': 'Desktop history', 'cwd': '/work'}];
    final carrier = _SessionCarrier((attempt, backend, cwd) async => attempt == 2 ? await stale.future : rows);
    final client = DshClient.withCarrier(carrier);
    addTearDown(client.close);
    final container = ProviderContainer(overrides: [
      activeHostProvider.overrideWith(() => _FixedHost(const HostRef.computer('delete-test'))),
      activeAgentBackendProvider.overrideWithValue('claude'),
      agentBackendsConnectionProvider.overrideWithValue(
        HostConnection(client: client, isLocal: false, kind: HostKind.computer, hostId: 'delete-test'),
      ),
      agentBackendsProvider.overrideWith((ref) async => const AgentBackendsSnapshot(backends: _allInstalledWithAcpDsh, live: [])),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: testTheme(Brightness.light),
        locale: AppLocale.zhCN,
        supportedLocales: AppLocale.supported,
        localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
        home: Scaffold(body: AgentSessionDrawerList(onClose: () {})),
      ),
    ));
    await _settle(tester);
    final action = find.byKey(const ValueKey('delete-selected'));
    final confirm = find.byKey(const ValueKey('agent-delete-confirm'));
    await tester.tap(action);
    await _settle(tester);
    expect(confirm, findsOneWidget);
    await tester.tap(find.text('取消'));
    await _settle(tester);
    expect(carrier.deletions, isEmpty);
    carrier.refuseDelete = true;
    await tester.tap(action);
    await _settle(tester);
    await tester.tap(confirm);
    await _settle(tester);
    expect(carrier.deletions, hasLength(1));
    expect(action, findsOneWidget);
    carrier.refuseDelete = false;
    unawaited(container.read(agentSessionsProvider(null).notifier).refresh());
    await tester.tap(action);
    await _settle(tester);
    await tester.tap(confirm);
    await _settle(tester);
    expect(carrier.deletions, hasLength(2));
    expect(action, findsNothing);
    stale.complete(rows);
    await _settle(tester);
    expect(action, findsNothing);
  });

  testWidgets('AgentSessionDrawerList recovers from aborted load instead of sticking on skeleton', (tester) async {
    final firstCall = Completer<List<Map<String, Object?>>>();
    final carrier = _SessionCarrier((attempt, backend, cwd) async {
      if (attempt == 1) return firstCall.future;
      return [
        {
          'id': 'sess-recovered',
          'title': '修复桌面端切换 Agent',
          'cwd': '/work/dsh-go',
          'updatedAt': desktopNow.millisecondsSinceEpoch,
        },
      ];
    });
    final client = DshClient.withCarrier(carrier);
    addTearDown(client.close);
    final conn = HostConnection(client: client, isLocal: false, kind: HostKind.computer, hostId: 'pc-skeleton-test');
    final showList = ValueNotifier(true);
    addTearDown(showList.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeHostProvider.overrideWith(() => _FixedHost(const HostRef.computer('pc-skeleton-test'))),
          activeConnectionProvider.overrideWithValue(AsyncData<HostConnection?>(conn)),
          activeAgentBackendProvider.overrideWithValue('claude'),
          agentBackendsProvider.overrideWith((ref) async => const AgentBackendsSnapshot(backends: _allInstalledWithAcpDsh, live: [])),
        ],
        child: MaterialApp(
          theme: testTheme(Brightness.light),
          locale: AppLocale.zhCN,
          supportedLocales: AppLocale.supported,
          localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: showList,
              builder: (_, visible, _) => visible
                  ? AgentSessionDrawerList(onClose: () {})
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(carrier.attempts, 1);
    expect(find.byType(AgentSessionSkeleton), findsOneWidget);

    // Unmount while attempt 1 is still in flight (disposes autoDispose agentSessionsProvider).
    showList.value = false;
    await tester.pump();
    await tester.pump();

    // Remount immediately (well within the 10s freshness window): must issue attempt 2 and resolve cleanly.
    showList.value = true;
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(carrier.attempts, 2);
    expect(find.byType(AgentSessionSkeleton), findsNothing);
    expect(find.text('修复桌面端切换 Agent'), findsOneWidget);

    firstCall.complete(const []);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ctrl+, does not stack duplicate SettingsScreen and shortcuts stay inert during first run', (
    tester,
  ) async {
    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _settle(tester);
    }

    final container = await _pumpDesktop(tester, firstRunDone: false);
    await ctrl(LogicalKeyboardKey.comma);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(DesktopFirstRun), findsOneWidget);

    await container.read(desktopFirstRunDoneProvider.notifier).finish();
    await _settle(tester);
    expect(find.byType(DesktopSidebar), findsOneWidget);

    await ctrl(LogicalKeyboardKey.comma);
    expect(find.byType(SettingsScreen), findsOneWidget);
    // Pressing Ctrl+, again while Settings is already open must not push a second copy.
    await ctrl(LogicalKeyboardKey.comma);
    expect(find.byType(SettingsScreen), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ctrl+K resurfaces open search from another tab and picking a DSH session switches back from agent', (
    tester,
  ) async {
    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _settle(tester);
    }

    final container = await _pumpDesktop(tester);
    // Start on Antigravity while DSH's remembered currentSessionProvider is still 's1'.
    await container.read(agentBackendChoiceProvider.notifier).select('acp:agy');
    await _settle(tester);
    expect(container.read(agentBackendChoiceProvider), 'acp:agy');
    expect(container.read(currentSessionProvider), 's1');

    // Open search via Ctrl+K, switch to 蜂巢, then press Ctrl+K again: brings search back without stacking.
    await ctrl(LogicalKeyboardKey.keyK);
    expect(find.byType(SessionSearchPage), findsOneWidget);

    container.read(desktopSectionProvider.notifier).show(DesktopSection.hive);
    await _settle(tester);
    expect(container.read(desktopSectionProvider), DesktopSection.hive);

    await ctrl(LogicalKeyboardKey.keyK);
    expect(container.read(desktopSectionProvider), DesktopSection.chat);
    expect(find.byType(SessionSearchPage), findsOneWidget);

    // Type query and pick the already-selected DSH session 's1': must switch agentBackendChoiceProvider back to null.
    await tester.enterText(
      find.descendant(of: find.byType(SessionSearchPage), matching: find.byType(TextField)),
      '修复',
    );
    await _settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(SessionSearchPage),
        matching: find.text('修复登录重复提交', findRichText: true),
      ),
    );
    await _settle(tester);
    expect(find.byType(SessionSearchPage), findsNothing);
    expect(container.read(agentBackendChoiceProvider), isNull);
    expect(container.read(currentSessionProvider), 's1');
    expect(container.read(desktopSectionProvider), DesktopSection.chat);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ctrl+K searches the active native catalog across projects', (tester) async {
    final carrier = _SessionCarrier((attempt, id, cwd) async => [
      {'id': 'old', 'title': 'Earlier desktop conversation', 'cwd': '/projectA'},
      {'id': 'new', 'title': 'Recent conversation', 'cwd': '/projectB'},
    ]);
    final client = DshClient.withCarrier(carrier);
    addTearDown(client.close);
    final container = await _pumpDesktop(tester, extra: [
      agentBackendsConnectionProvider.overrideWithValue(
        HostConnection(client: client, isLocal: false, kind: HostKind.computer, hostId: 'this'),
      ),
    ]);
    await container.read(agentBackendChoiceProvider.notifier).select('codex');
    await _settle(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(tester);
    final search = find.byType(AgentHistorySheet);
    expect(search, findsOneWidget);
    await tester.enterText(find.descendant(of: search, matching: find.byType(TextField)), 'earlier');
    await _settle(tester);
    expect(find.descendant(of: search, matching: find.text('Earlier desktop conversation')), findsOneWidget);
    expect(find.descendant(of: search, matching: find.text('Recent conversation')), findsNothing);
    expect(find.byType(SessionSearchPage), findsNothing);
  });
}

class _SelectedNativeChat extends AgentChatController {
  @override
  AgentChatView build() => AgentChatView(
    backendId: 'claude',
    saved: (sessionId: 'gone', cwd: '/native', title: 'Previous'),
  );

  @override
  void forgetMissing(String id) {
    if (state.sessionId == id) state = AgentChatView(backendId: 'claude');
  }
}

class _FixedHost extends ActiveHostController {
  _FixedHost(this.host);
  final HostRef host;

  @override
  HostRef build() => host;
}

class _FixedKnown extends KnownAgents {
  _FixedKnown(this.items);
  final List<KnownAgent> items;

  @override
  List<KnownAgent> build() => items;
}
