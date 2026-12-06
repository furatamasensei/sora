// The square that holds a picture Sora is drawing: a shimmering 1:1 tile in the picture's place, nothing written
// under it, so the owner sees work happening the moment the picture tool starts.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_micro_interactions/flutter_micro_interactions.dart';

class PictureComing extends StatelessWidget {
  const PictureComing({super.key});

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: LayoutBuilder(
      builder: (context, box) => LoadingSkeleton(
        width: double.infinity,
        height: box.maxHeight,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
    ),
  );
}

/// The 16:9 place a deck will fill, shimmering while Sora composes it, so the wait looks like the card that follows.
class DeckComing extends StatelessWidget {
  const DeckComing({super.key});

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: LayoutBuilder(
      builder: (context, box) => LoadingSkeleton(
        width: double.infinity,
        height: box.maxHeight,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
    ),
  );
}
