import 'package:flutter/material.dart';

import '../../common/smooth_size.dart';
import '../../theme/theme.dart';
import 'code_block.dart';

final _page = RegExp(r'<!doctype\s+html|<html[\s>]|<body[\s>]', caseSensitive: false);

/// A whole page rather than a fragment: what opens as the page by default.
bool isHtmlPage(String source) => _page.hasMatch(source.length > 4096 ? source.substring(0, 4096) : source);

/// Whether ```html fences get a preview on this device (a WebView).
bool get htmlPreviewSupported => false;

class HtmlFenceBlock extends StatelessWidget {
  const HtmlFenceBlock({super.key, required this.code, required this.closed});

  /// The fence's text, cursor removed.
  final String code;

  /// Written in full: only then can it be shown as a page.
  final bool closed;

  @override
  Widget build(BuildContext context) {
    final child = CodeBlock(
      code: code,
      language: 'html',
      replyActions: true,
    );
    final duration = AppMotion.of(context, AppMotion.standard);
    return SmoothSize(
      duration: duration,
      curve: AppMotion.std,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: duration,
        reverseDuration: Duration.zero,
        switchInCurve: AppMotion.enter,
        switchOutCurve: AppMotion.exit,
        layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
        child: KeyedSubtree(key: const ValueKey('code'), child: child),
      ),
    );
  }
}
