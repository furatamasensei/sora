import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../data/pair_feed.dart';

/// The glasses' latest scan thumbnail, blown up with hard pixel edges.
class CameraView extends StatelessWidget {
  const CameraView(this.feed, {super.key});
  final PairFeed? feed;

  @override
  Widget build(BuildContext context) {
    final b = feed;
    // no link without the Bluetooth and mic permissions (the home screen starts it only with both)
    if (b == null) return Text(context.l10n.glassesCameraOff);
    return ValueListenableBuilder(
      valueListenable: b.scan,
      builder: (_, s, _) => s == null
          ? Text(context.l10n.glassesCameraWaiting)
          : Center(
              child: AspectRatio(
                aspectRatio: s.$1 / s.$2,
                child: CustomPaint(painter: _Gray(s)),
              ),
            ),
    );
  }
}

/// One rect per pixel: nearest-neighbour scaling without decoding an image every frame.
class _Gray extends CustomPainter {
  _Gray(this.s);
  final (int, int, List<int>) s;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h, px) = s;
    final (cw, ch) = (size.width / w, size.height / h);
    final p = Paint()..isAntiAlias = false;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = px[y * w + x];
        canvas.drawRect(Rect.fromLTWH(x * cw, y * ch, cw, ch), p..color = Color.fromARGB(255, v, v, v));
      }
    }
  }

  @override
  bool shouldRepaint(_Gray old) => old.s != s;
}
