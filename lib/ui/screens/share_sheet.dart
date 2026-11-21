// 分享面板（P2-6）：预览 + 导出 PNG + 调系统分享。
//
// 用 RepaintBoundary 把卡片渲染成图，避免「截图」这种二次操作；
// 图片与文字都不含坐标（见 ShareCard 的约束）。
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../theme/u02_gradient.dart';
import '../widgets/share_card.dart';
import '../../domain/view/view_data.dart';

Future<void> showShareSheet(BuildContext context, ViewData view) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (BuildContext sheetContext) {
      final theme = Theme.of(sheetContext);
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(UiRadius.xl),
        ),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: ColoredBox(
            color: theme.scaffoldBackgroundColor.withValues(alpha: 0.86),
            child: _ShareSheet(view: view),
          ),
        ),
      );
    },
  );
}

class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.view});

  final ViewData view;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  final GlobalKey _boundaryKey = GlobalKey();
  final GradientCache _gradientCache = GradientCache();
  bool _sharing = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final view = widget.view;
    final colors = _gradientCache.resolve(
      base: view.gradientBase,
      isDay: view.isDay,
      localHour: view.localHour,
      cloudCover: view.cloudCover,
    );
    final maxHeight = MediaQuery.sizeOf(context).height * 0.62;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          UiSpacing.lg,
          UiSpacing.sm,
          UiSpacing.lg,
          UiSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(UiRadius.pill),
                ),
              ),
            ),
            const SizedBox(height: UiSpacing.md),
            Text(
              UiStrings.sharePreviewTitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: UiSpacing.md),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: RepaintBoundary(
                    key: _boundaryKey,
                    child: ShareCard(view: view, colors: colors),
                  ),
                ),
              ),
            ),
            const SizedBox(height: UiSpacing.md),
            SizedBox(
              height: kMinTouchTarget + 4,
              child: FilledButton.icon(
                onPressed: _sharing ? null : _share,
                icon: _sharing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.ios_share, size: 20),
                label: const Text(UiStrings.share),
              ),
            ),
            const SizedBox(height: UiSpacing.xs),
            Text(
              UiStrings.sharePrivacyNote,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _share() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sharing = true);
    try {
      // 先取分享锚点（iPad 需要），避免 await 之后再用 context。
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      final bytes = await _renderPng();

      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[
            XFile.fromData(
              bytes,
              mimeType: 'image/png',
              name: 'qinglan-weather.png',
            ),
          ],
          text: shareTextFor(widget.view),
          subject: '${widget.view.cityName}天气',
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      // 没有分享面板（模拟器/桌面）或插件异常时，不能把 App 带崩。
      messenger.showSnackBar(
        const SnackBar(content: Text(UiStrings.shareFailed)),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<Uint8List> _renderPng() async {
    final boundary = _boundaryKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) {
      throw StateError('share card not painted');
    }
    final image = await boundary.toImage(pixelRatio: 3);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('png encode failed');
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}
