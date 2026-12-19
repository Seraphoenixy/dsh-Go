// Dependency direction in lib/: ui/ may import anything; nothing outside ui/
// imports ui/ (the entry points main.dart and app.dart aside). The edges that
// predate this guard are listed below. The list only shrinks: remove an edge
// here when the import goes away, never add one — put the shared type or
// function outside ui/ instead (docs/architecture.md, 目录).
//
// `cd app && dart run tool/import_graph.dart --edges` prints the current edges.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/import_graph.dart';

const _allowed = {
  'links/app_links.dart -> ui/share_hosted/hosted_link_host.dart',
  'links/computer_links.dart -> ui/remote/pairing_page.dart',
  'links/page_links.dart -> ui/companion/companion_page.dart',
  'links/page_links.dart -> ui/features/feature_catalog.dart',
  'links/page_links.dart -> ui/settings/index/settings_pages.dart',
  'pets/pet_overlay_bridge.dart -> ui/common/app_dialog.dart',
  'pets/pet_voice_dialog.dart -> ui/chat/voice/voice_controller.dart',
  'pets/pet_voice_dialog.dart -> ui/theme/app_icons.dart',
  'share_code/conversation_export.dart -> ui/chat/tool_view.dart',
  'ui_config/ui_config_icons.dart -> ui/theme/app_icons.dart',
  'ui_config/widgets/from_ui_json_badge.dart -> ui/common/app_sheet.dart',
  'ui_config/widgets/from_ui_json_badge.dart -> ui/engine_settings/field_row.dart',
  'ui_config/widgets/from_ui_json_badge.dart -> ui/settings/settings_widgets.dart',
  'ui_config/widgets/ui_config_status.dart -> ui/common/app_sheet.dart',
  'ui_config/widgets/ui_config_status.dart -> ui/common/brief_notice.dart',
  'ui_config/widgets/ui_config_status.dart -> ui/settings/settings_widgets.dart',
  'ui_config/widgets/ui_config_status.dart -> ui/theme/app_icons.dart',
  'ui_config/widgets/ui_config_status.dart -> ui/theme/theme.dart',
};

void main() {
  final edges = nonUiToUiEdges(scanLib(Directory('lib'))).toSet();

  test('nothing outside ui/ starts importing ui/', () {
    final added = edges.difference(_allowed).toList()..sort();
    expect(added, isEmpty, reason: 'New imports of ui/ from outside it; move what they use out of ui/ instead.');
  });

  test('the allowlist names only edges that still exist', () {
    final gone = _allowed.difference(edges).toList()..sort();
    expect(gone, isEmpty, reason: 'These imports are gone; delete them from _allowed.');
  });

  test('the scanner finds relative, package, conditional and export edges', () {
    final root = Directory.systemTemp.createTempSync('import_direction');
    addTearDown(() => root.deleteSync(recursive: true));
    void write(String path, String source) =>
        (File('${root.path}/lib/$path')..createSync(recursive: true))..writeAsStringSync(source);
    write('ui/a.dart', '');
    write('ui/b.dart', '');
    write('ui/c.dart', '');
    write('ui/d.dart', "import '../state/s.dart';");
    write('state/s.dart', '''
import 'dart:async';
import 'package:flutter/widgets.dart';
import '../ui/a.dart' show A;
import 'package:dsh_app/ui/b.dart'
    if (dart.library.io) '../ui/c.dart';
export 'other.dart';
''');
    write('state/other.dart', "export '../ui/d.dart';");
    write('app.dart', "import 'ui/a.dart';");

    final graph = scanLib(Directory('${root.path}/lib'));
    expect(nonUiToUiEdges(graph), [
      'state/other.dart -> ui/d.dart',
      'state/s.dart -> ui/a.dart',
      'state/s.dart -> ui/b.dart',
      'state/s.dart -> ui/c.dart',
    ]);
    expect(cycles(graph), [
      ['state/other.dart', 'state/s.dart', 'ui/d.dart'],
    ]);
  });
}
