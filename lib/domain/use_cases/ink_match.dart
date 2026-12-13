import 'dart:math' as math;
import 'dart:ui';
import '../models/note_models.dart';

/// Match short handwritten queries without sending any ink to a service.
/// Resample by distance so zoom, pressure and writing speed don't matter.
class InkMatch {
  static const samples = 12;
  static List<Offset> _sample(List<Offset> points) {
    if (points.length < 2) return List.filled(samples, points.first);
    final lengths = <double>[0];
    for (int i = 1; i < points.length; i++) {
      lengths.add(lengths.last + (points[i] - points[i - 1]).distance);
    }
    if (lengths.last < .01) return List.filled(samples, points.first);
    var j = 1;
    return List.generate(samples, (i) {
      final d = lengths.last * i / (samples - 1);
      while (j + 1 < points.length && lengths[j] < d) {
        j++;
      }
      final span = lengths[j] - lengths[j - 1];
      return Offset.lerp(
        points[j - 1],
        points[j],
        span == 0 ? 0 : (d - lengths[j - 1]) / span,
      )!;
    });
  }

  static List<Offset> _normal(Iterable<List<Offset>> lines) {
    final pts = lines.expand((v) => v).toList();
    var box = Rect.fromPoints(pts.first, pts.first);
    for (final p in pts) {
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    final scale = math.max(1.0, box.longestSide);
    return [for (final p in pts) (p - box.center) / scale];
  }

  static double distance(List<List<Offset>> input, List<NoteStroke> strokes) {
    final n = input.length;
    if (n < 1 || n > 24 || input.any((s) => s.isEmpty)) return 1;
    final query = _normal(input.map(_sample));
    final lines = strokes
        .where((s) => !s.isHighlighter && s.points.isNotEmpty)
        .map((s) => _sample([for (final p in s.points) p.offset]))
        .toList();
    var best = 1.0;
    for (int start = 0; start <= lines.length - n; start++) {
      final candidate = _normal(lines.getRange(start, start + n));
      double sum = 0;
      for (int i = 0; i < query.length; i += samples) {
        double forward = 0, reverse = 0;
        for (int j = 0; j < samples; j++) {
          forward += (query[i + j] - candidate[i + j]).distanceSquared;
          reverse +=
              (query[i + j] - candidate[i + samples - 1 - j]).distanceSquared;
        }
        sum += math.min(forward, reverse);
        if (sum > best * best * query.length) break;
      }
      best = math.min(best, math.sqrt(sum / query.length));
      if (best == 0) break;
    }
    return best;
  }

  static List<({int page, double distance})> rank(
    List<List<Offset>> input,
    List<NotePage> pages,
  ) {
    final results = <({int page, double distance})>[];
    for (final (index, pg) in pages.indexed) {
      final d = distance(input, pg.filtered().strokes);
      if (d < .18) results.add((page: index, distance: d));
    }
    results.sort((a, b) => a.distance.compareTo(b.distance));
    return results;
  }
}
