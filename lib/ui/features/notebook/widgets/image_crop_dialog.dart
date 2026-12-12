import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../../domain/models/note_models.dart';

/// Interactive 4-border diagram crop dialog (preserves clean whitespace padding
/// and allows non-destructive re-cropping at any time).
Future<NoteImageElement?> showImageCropDialog(
  BuildContext context,
  NoteImageElement element,
) {
  final Uint8List bytes = base64Decode(element.imageBase64);
  Rect crop = element.normalizedCrop;
  double opacity = element.opacity;

  return showDialog<NoteImageElement>(
    context: context,
    builder: (BuildContext ctx) {
      return StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setModal) {
          return AlertDialog(
            title: const Text('Crop & Adjust Diagram / Image'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    height: 300,
                    width: 420,
                    child: LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints box) {
                        final double w = box.maxWidth;
                        final double h = box.maxHeight;
                        final Rect pxRect = Rect.fromLTWH(
                          crop.left * w,
                          crop.top * h,
                          crop.width * w,
                          crop.height * h,
                        );
                        return Stack(
                          children: <Widget>[
                            Positioned.fill(
                              child: ColoredBox(
                                color: const Color(0xFF0F172A),
                                child: Opacity(
                                  opacity: 0.42,
                                  child: Image.memory(bytes, fit: BoxFit.fill),
                                ),
                              ),
                            ),
                            // Highlighted active crop window
                            Positioned.fromRect(
                              rect: pxRect,
                              child: ClipRect(
                                child: Stack(
                                  children: <Widget>[
                                    Positioned(
                                      left: -pxRect.left,
                                      top: -pxRect.top,
                                      width: w,
                                      height: h,
                                      child: Image.memory(
                                        bytes,
                                        fit: BoxFit.fill,
                                      ),
                                    ),
                                    Positioned.fill(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: const Color(0xFF38BDF8),
                                            width: 2.0,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            // Top-Left Crop Handle
                            _cropHandle(
                              x: pxRect.left,
                              y: pxRect.top,
                              onDrag: (Offset d) {
                                setModal(() {
                                  final double nl = (crop.left + d.dx / w)
                                      .clamp(0.0, crop.right - 0.08);
                                  final double nt = (crop.top + d.dy / h).clamp(
                                    0.0,
                                    crop.bottom - 0.08,
                                  );
                                  crop = Rect.fromLTRB(
                                    nl,
                                    nt,
                                    crop.right,
                                    crop.bottom,
                                  );
                                });
                              },
                            ),
                            // Bottom-Right Crop Handle
                            _cropHandle(
                              x: pxRect.right,
                              y: pxRect.bottom,
                              onDrag: (Offset d) {
                                setModal(() {
                                  final double nr = (crop.right + d.dx / w)
                                      .clamp(crop.left + 0.08, 1.0);
                                  final double nb = (crop.bottom + d.dy / h)
                                      .clamp(crop.top + 0.08, 1.0);
                                  crop = Rect.fromLTRB(
                                    crop.left,
                                    crop.top,
                                    nr,
                                    nb,
                                  );
                                });
                              },
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      const Text('Opacity'),
                      Expanded(
                        child: Slider(
                          value: opacity,
                          min: 0.2,
                          max: 1.0,
                          onChanged: (double v) => setModal(() => opacity = v),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setModal(() {
                          crop = const Rect.fromLTWH(0, 0, 1, 1);
                          opacity = 1.0;
                        }),
                        child: const Text('Reset Full'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final double scaleW =
                      (crop.width / element.normalizedCrop.width).clamp(
                        0.25,
                        4.0,
                      );
                  final double scaleH =
                      (crop.height / element.normalizedCrop.height).clamp(
                        0.25,
                        4.0,
                      );
                  Navigator.pop(
                    ctx,
                    element.copyWith(
                      normalizedCrop: crop,
                      opacity: opacity,
                      rect: Rect.fromLTWH(
                        element.rect.left,
                        element.rect.top,
                        (element.rect.width * scaleW).clamp(48.0, 1000.0),
                        (element.rect.height * scaleH).clamp(48.0, 1000.0),
                      ),
                    ),
                  );
                },
                child: const Text('Apply Crop'),
              ),
            ],
          );
        },
      );
    },
  );
}

Widget _cropHandle({
  required double x,
  required double y,
  required ValueChanged<Offset> onDrag,
}) {
  return Positioned(
    left: x - 11,
    top: y - 11,
    width: 22,
    height: 22,
    child: GestureDetector(
      onPanUpdate: (DragUpdateDetails d) => onDrag(d.delta),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF2563EB),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.2),
        ),
      ),
    ),
  );
}
