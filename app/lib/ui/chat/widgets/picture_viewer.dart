// A plugin gallery's pictures (plugin-ui-v3 §4.2) and an agent's image
// attachments: black in both themes, the batch side by side (swipe; not while
// zoomed), pinch to 8×, double-tap to 2.5×. Top: back and 「2 / 4」 (one
// picture: its name), save and share mirrored on the right, 44 glass keys 12
// from the edges. A plugin's pictures have no capsule: the plugin's name sits
// at the bottom left. A tap on the picture hides and shows all of it. Saving
// and sharing use the file's own bytes.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../l10n/l10n.dart';
import '../../shell/page_frame.dart' show GlassIconButton;
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import 'image_actions.dart' show GallerySaveButton, shareImageFile;
import 'image_gallery.dart' show ImagePager, ZoomableImage;
import 'media_image_feedback.dart';
import '../render/markdown_image.dart' show imageErrorText;

class ViewerPicture {
  const ViewerPicture({required this.image, required this.name, required this.bytes, this.label, this.width, this.height});
  final ImageProvider image;
  final String name;
  final Future<Uint8List> Function() bytes;
  final String? label;
  final int? width;
  final int? height;
}

/// The viewer's measured geometry.
abstract final class MediaViewerMetrics {
  /// Screen edges → keys.
  static const side = 12.0;

  /// Status bar → the keys.
  static const top = 6.0;
  static const capsuleMaxWidth = 400.0;
  static const maxScale = ZoomableImage.maxScale;
  static const doubleTapScale = ZoomableImage.doubleTapScale;
}

/// Opens a plugin gallery's [pictures] at [index], under [source] (the
/// plugin's name).
Future<void> openPictureViewer(
  BuildContext context, {
  required List<ViewerPicture> pictures,
  int index = 0,
  String? source,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: AppMotion.of(context, AppMotion.standard),
      reverseTransitionDuration: AppMotion.of(context, AppMotion.quick),
      pageBuilder: (context, animation, _) => FadeTransition(
        opacity: animation,
        child: MediaViewerPage.pictures(pictures: pictures, initial: index, source: source),
      ),
    ),
  );
}

/// A plugin gallery's tap (`DshUiPictureViewer` in plugin views and genui
/// cards): its pictures in this viewer.
void openGalleryPictures(BuildContext context, List<ViewerPicture> pictures, int index, String? source) {
  unawaited(openPictureViewer(context, pictures: pictures, index: index, source: source));
}

class MediaViewerPage extends StatefulWidget {
  const MediaViewerPage.pictures({super.key, required this.pictures, this.initial = 0, this.source});

  final List<ViewerPicture> pictures;

  /// Where [pictures] come from (a plugin's name).
  final String? source;
  final int initial;

  @override
  State<MediaViewerPage> createState() => _MediaViewerPageState();
}

class _MediaViewerPageState extends State<MediaViewerPage> {
  late int _index = widget.initial.clamp(0, widget.pictures.length - 1);
  bool _chrome = true;

  @override
  Widget build(BuildContext context) {
    final pictures = widget.pictures;
    final l10n = context.l10n;
    final padding = MediaQuery.paddingOf(context);
    final picture = pictures[_index.clamp(0, pictures.length - 1)];
    final title = pictures.length > 1 ? l10n.mediaPageOf(_index + 1, pictures.length) : picture.name;
    final duration = AppMotion.of(context, AppMotion.quick);
    final surfaces = DshSurfaces.of(context);
    final bytes = picture.bytes;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: ImagePager(
                initialPage: _index,
                itemCount: pictures.length,
                tapWhenZoomed: true,
                onTap: () => setState(() => _chrome = !_chrome),
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => _PicturePage(
                  key: ValueKey(i),
                  picture: pictures[i],
                  label: pictures[i].label,
                ),
              ),
            ),
            Theme(
              data: buildDarkTheme(accent: surfaces.accent, glassBlur: surfaces.blurEnabled),
              child: Builder(
                builder: (context) => IgnorePointer(
                  ignoring: !_chrome,
                  child: AnimatedOpacity(
                    opacity: _chrome ? 1 : 0,
                    duration: duration,
                    curve: AppMotion.std,
                    child: Stack(
                      children: [
                        Positioned(
                          top: padding.top + MediaViewerMetrics.top,
                          left: MediaViewerMetrics.side + padding.left,
                          right: MediaViewerMetrics.side + padding.right,
                          child: Row(
                            children: [
                              GlassIconButton(
                                icon: AppIcons.back,
                                tooltip: l10n.commonBack,
                                grouped: false,
                                onPressed: () => Navigator.of(context).maybePop(),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.tabular(
                                    Theme.of(context).textTheme.titleMedium!.copyWith(color: Colors.white),
                                  ),
                                ),
                              ),
                              if (bytes != null) ...[
                                const SizedBox(width: 12),
                                GallerySaveButton(load: bytes, name: picture.name, grouped: false),
                                const SizedBox(width: 8),
                                GlassIconButton(
                                  icon: AppIcons.share,
                                  tooltip: l10n.commonShare,
                                  grouped: false,
                                  onPressed: () => unawaited(shareImageFile(context, bytes, name: picture.name)),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (widget.source case final source?)
                          Positioned(
                            left: MediaViewerMetrics.side + padding.left,
                            right: MediaViewerMetrics.side + padding.right,
                            bottom: math.max(padding.bottom, MediaViewerMetrics.side),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: MediaViewerMetrics.capsuleMaxWidth),
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: MediaOverlayLabel(text: source),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture itself; the shared pager owns its zoom and drag gestures.
class _PicturePage extends StatefulWidget {
  const _PicturePage({super.key, required this.picture, this.label});

  final ViewerPicture picture;
  final String? label;

  @override
  State<_PicturePage> createState() => _PicturePageState();
}

class _PicturePageState extends State<_PicturePage> {
  int _attempt = 0;

  Future<void> _retry() async {
    await widget.picture.image.evict();
    if (!mounted) return;
    setState(() => _attempt += 1);
  }

  Widget _bitmap(ImageProvider provider) => Image(
    key: ValueKey((widget.picture, _attempt)),
    image: provider,
    fit: BoxFit.contain,
    semanticLabel: widget.label,
    gaplessPlayback: true,
    frameBuilder: (context, child, frame, sync) => sync || frame != null
        ? child
        : Stack(fit: StackFit.expand, children: [const MediaImageFeedback(dark: true), child]),
    errorBuilder: (context, error, stack) =>
        MediaImageFeedback(error: imageErrorText(error), onRetry: _retry, dark: true),
  );

  @override
  Widget build(BuildContext context) => Center(child: _bitmap(widget.picture.image));
}

/// A small label over a picture: 60% black, white text, radius 8, 20 high —
/// readable on any picture, the same in both themes.
class MediaOverlayLabel extends StatelessWidget {
  const MediaOverlayLabel({super.key, required this.text});

  final String text;

  static const height = 20.0;

  @override
  Widget build(BuildContext context) {
    final style = AppType.tabular(
      Theme.of(context).textTheme.labelSmall!.copyWith(color: Colors.white, height: 1.2, fontSize: 11.5),
    );
    // Hugs its text wherever it is put (no alignment: that would stretch it).
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: ShapeDecoration(color: Colors.black.withValues(alpha: 0.6), shape: Squircle.border(8)),
      child: Center(widthFactor: 1, child: Text(text, maxLines: 1, style: style)),
    );
  }
}
