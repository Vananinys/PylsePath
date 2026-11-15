import 'package:flutter/material.dart';

import '../models/adventure_card_data.dart';

/// This same widget is painted for preview and PNG export. No network requests.
class AdventureShareCard extends StatelessWidget {
  const AdventureShareCard({
    super.key,
    required this.data,
    required this.composition,
  });
  final AdventureCardData data;
  final AdventureComposition composition;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final journey = composition == AdventureComposition.journey;
    final minimal = composition == AdventureComposition.minimal;
    final foreground = journey ? colors.onPrimaryContainer : colors.onSurface;
    final accent = journey ? colors.onPrimaryContainer : colors.primary;
    final visual = data.photos.isNotEmpty || data.trace.isNotEmpty;
    Widget photo(int index) => ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.memory(
        data.photos[index],
        fit: BoxFit.cover,
        width: double.infinity,
        errorBuilder: (_, _, _) =>
            const Center(child: Icon(Icons.broken_image_outlined)),
      ),
    );
    final images = data.photos.isEmpty
        ? null
        : SizedBox(
            height: minimal ? 130 : 190,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 2, child: photo(0)),
                if (data.photos.length > 1) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(child: photo(1)),
                        if (data.photos.length > 2) ...[
                          const SizedBox(height: 6),
                          Expanded(child: photo(2)),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
    final track = data.trace.isEmpty
        ? null
        : SizedBox(
            height: minimal ? 130 : 180,
            child: CustomPaint(
              painter: AdventureTracePainter(data.trace, accent),
              size: Size.infinite,
            ),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: journey
                ? [colors.primaryContainer, colors.surfaceContainerLow]
                : [colors.surface, colors.surfaceContainerLow],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.explore_outlined, size: 20, color: accent),
                  const SizedBox(width: 8),
                  Text(
                    'PulsePath',
                    style: TextStyle(
                      fontSize: 14,
                      color: accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                data.title.trim().isEmpty
                    ? 'Моё приключение'
                    : data.title.trim(),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: data.title.length > 48 ? 24 : (minimal ? 26 : 30),
                  height: 1.1,
                  color: foreground,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                data.activity,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: foreground),
              ),
              if (visual) const SizedBox(height: 20),
              if (composition == AdventureComposition.journal && images != null)
                images,
              if (track != null) track,
              if (composition != AdventureComposition.journal && images != null)
                images,
              if (composition == AdventureComposition.journal &&
                  track != null &&
                  images != null)
                const SizedBox(height: 8),
              if (data.metrics.isNotEmpty) ...[
                const SizedBox(height: 24),
                Wrap(
                  spacing: 20,
                  runSpacing: 16,
                  children: [
                    for (final metric in data.metrics)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            metric.value,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: foreground,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            metric.label,
                            style: TextStyle(fontSize: 11, color: foreground),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              Text(
                'СОХРАНЯЙ МОМЕНТЫ · ОТКРЫВАЙ НОВОЕ',
                style: TextStyle(
                  fontSize: 9,
                  letterSpacing: 1.1,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AdventureTracePainter extends CustomPainter {
  const AdventureTracePainter(this.segments, this.color);
  final List<List<Offset>> segments;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide - 20;
    Offset project(Offset p) => Offset(
      (size.width - side) / 2 + p.dx * side,
      (size.height - side) / 2 + p.dy * side,
    );
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final segment in segments) {
      if (segment.length < 2) continue;
      final path = Path()
        ..moveTo(project(segment.first).dx, project(segment.first).dy);
      for (final p in segment.skip(1)) {
        final q = project(p);
        path.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(AdventureTracePainter old) =>
      old.segments != segments || old.color != color;
}
