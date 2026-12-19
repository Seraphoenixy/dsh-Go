// DSH-only capabilities (web search, media, plugins and plugin settings rows)
// are removed from the global settings hub and from the settings search index.

import 'package:dsh_app/desktop/platform.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/ui/settings/index/settings_pages.dart';
import 'package:dsh_app/ui/settings/search/settings_search.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

HostConnection _connection({required bool hasDsh}) => HostConnection(
  client: DshClient(DshConnection(Uri(scheme: 'http', host: '127.0.0.1', port: 1))),
  label: '电脑',
  isLocal: false,
  kind: HostKind.ssh,
  hostId: 'agents-only',
  hasDsh: hasDsh,
);

List<Override> _overrides({HostConnection? connection}) => [
  localRuntimeProvider.overrideWith(
    () => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus)),
  ),
  settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
  activeConnectionProvider.overrideWithValue(AsyncData(connection)),
];

Future<void> _pumpSettings(WidgetTester tester, List<Override> overrides) async {
  usePhoneSurface(tester);
  // Tall enough that the capability and appearance groups are built together.
  tester.view.physicalSize = const Size(390 * 2, 2200 * 2);
  await tester.pumpWidget(goldenApp(home: const SettingsScreen(), brightness: Brightness.light, overrides: overrides));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.text(appL10n.hubSettingsAppearance), findsOneWidget);
}

Finder _capability(String label) => find.text(label);

void main() {
  testWidgets('settings hub has no DSH-only capability entries', (tester) async {
    await _pumpSettings(tester, _overrides(connection: _connection(hasDsh: false)));

    expect(_capability(appL10n.hubGroupCapabilities), findsOneWidget);
    expect(_capability(appL10n.phoneControlTitle), findsOneWidget);
    for (final label in const ['联网搜索', 'Web search', '图像与视频', 'Images and video']) {
      expect(_capability(label), findsNothing, reason: label);
    }
    expect(_capability(appL10n.hubPlugins), findsNothing);
  });

  testWidgets('desktop hides the empty capabilities group', (tester) async {
    debugDesktop = true;
    addTearDown(() => debugDesktop = false);
    await _pumpSettings(tester, _overrides(connection: _connection(hasDsh: false)));

    expect(_capability(appL10n.hubGroupCapabilities), findsNothing);
    for (final label in const ['联网搜索', 'Web search', '图像与视频', 'Images and video']) {
      expect(_capability(label), findsNothing, reason: label);
    }
    expect(_capability(appL10n.hubPlugins), findsNothing);
  });

  test('settings index and search have no web search, media or plugin entries', () {
    const removedIds = {'page:webSearch', 'page:media', 'page:plugins', 'plugins-market', 'web-search-key'};
    expect(SettingsIndex.spots.where((spot) => removedIds.contains(spot.id)), isEmpty);
    for (final link in ['web-search', 'media', 'plugins', 'web-search-key', 'plugins-market']) {
      expect(SettingsIndex.pageForLink(link), isNull, reason: link);
      expect(SettingsIndex.spotForLink(link), isNull, reason: link);
      expect(settingsPageForLink(link), isNull, reason: link);
    }

    List<SearchHit> search(String query) => searchSettings(
      query,
      spots: SettingsIndex.spots,
      features: const [],
      active: appL10n,
      zh: lookupL10n(AppLocale.zhCN),
      en: lookupL10n(AppLocale.en),
    );

    for (final query in const ['联网搜索', 'Web search', '图像与视频', 'Images and video']) {
      expect(search(query).where((hit) => hit.spot != null), isEmpty, reason: query);
    }
    expect(search(appL10n.hubPlugins).where((hit) => removedIds.contains(hit.spot?.id)), isEmpty);
  });
}
