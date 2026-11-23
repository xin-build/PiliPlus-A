import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

class SimpleVideo extends StatefulWidget {
  final Color fill;
  final VideoController controller;
  final double? aspectRatio;
  final FilterQuality filterQuality;

  const SimpleVideo({
    super.key,
    this.fill = Colors.black,
    required this.controller,
    this.aspectRatio,
    this.filterQuality = FilterQuality.low,
  });

  @override
  State<SimpleVideo> createState() => SimpleVideoState();
}

class SimpleVideoState extends State<SimpleVideo> {
  late double _devicePixelRatio;
  late bool _visible;
  late bool _hasRenderedFrame;

  late StreamSubscription<(int, int)> _subscription;

  void _initControllerState() {
    final state = widget.controller.player.state;
    final curId = widget.controller.id.value;
    final curRect = widget.controller.rect.value;
    _visible = state.width > 0 && state.height > 0;
    _hasRenderedFrame =
        _visible &&
        curId != null &&
        curRect != null &&
        curRect.width > 1.0 &&
        curRect.height > 1.0;

    // --------------------------------------------------
    // Do not show the video frame until width & height are available.
    // Once a real frame has been rendered, keep showing the previous frame
    // across playlist item replacements until explicit stop/clear.
    _subscription = widget.controller.player.stream.size.listen((value) {
      final hasSize = value.$1 > 0 && value.$2 > 0;
      bool nextVisible = _visible;
      if (hasSize) {
        _hasRenderedFrame = true;
        nextVisible = true;
      } else if (!_hasRenderedFrame ||
          widget.controller.player.state.playlist.medias.isEmpty) {
        _hasRenderedFrame = false;
        nextVisible = false;
      }
      if (_visible != nextVisible) {
        if (mounted) {
          setState(() {
            _visible = nextVisible;
          });
        } else {
          _visible = nextVisible;
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _initControllerState();
  }

  @override
  void didUpdateWidget(covariant SimpleVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _subscription.cancel();
      _initControllerState();
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
  }

  @override
  Widget build(BuildContext context) {
    final ctr = widget.controller;
    return ValueListenableBuilder<({int? id, Rect? rect})>(
      valueListenable: ctr.output,
      builder: (context, output, _) {
        final id = output.id;
        final rect = output.rect;
        if (id != null && rect != null && _visible) {
          if (rect.width > 1.0 && rect.height > 1.0) {
            _hasRenderedFrame = true;
          }
          final showPlaceholder =
              !_hasRenderedFrame && rect.width <= 1.0 && rect.height <= 1.0;
          return SizedBox(
            width: widget.aspectRatio == null
                ? rect.width / _devicePixelRatio
                : rect.height / _devicePixelRatio * widget.aspectRatio!,
            height: rect.height / _devicePixelRatio,
            child: Stack(
              children: [
                Texture(textureId: id, filterQuality: widget.filterQuality),
                if (showPlaceholder)
                  Positioned.fill(child: ColoredBox(color: widget.fill)),
              ],
            ),
          );
        }
        return const SizedBox();
      },
    );
  }
}
