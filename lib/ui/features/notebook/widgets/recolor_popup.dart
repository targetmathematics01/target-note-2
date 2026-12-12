import 'package:flutter/material.dart';
import 'notebook_dialogs.dart';
import '../../../../domain/models/paper_ink.dart';

/// Anchored color-picker popup shown right next to the Recolor icon button
/// on Lasso selections and Text/Math boxes.
Future<int?> showRecolorPopup(
  BuildContext buttonContext, {
  required int initialColor,
  PaperInk ink = PaperInk.original,
}) async {
  const List<int> swatches = <int>[
    0xFF1A3FA0, // Ink Royal Blue
    0xFF0F172A, // Slate Black
    0xFFDC2626, // Crimson Red
    0xFF059669, // Emerald Green
    0xFF7C3AED, // Violet
    0xFFD97706, // Amber
    0xFF0284C7, // Sky Blue
    0xFFBE185D, // Rose Magenta
    0xFF0D9488, // Teal
    0xFFEA580C, // Deep Orange
    0xFFFFEB3B, // Marker Yellow
    0xFF4ADE80, // Marker Mint
  ];

  final RenderBox? buttonBox = buttonContext.findRenderObject() as RenderBox?;
  final RenderBox? overlay =
      Overlay.maybeOf(buttonContext)?.context.findRenderObject() as RenderBox?;

  RelativeRect position = const RelativeRect.fromLTRB(200, 140, 200, 140);
  if (buttonBox != null && overlay != null) {
    final Offset topLeft = buttonBox.localToGlobal(
      Offset.zero,
      ancestor: overlay,
    );
    final Offset bottomRight = buttonBox.localToGlobal(
      buttonBox.size.bottomRight(Offset.zero),
      ancestor: overlay,
    );
    position = RelativeRect.fromRect(
      Rect.fromPoints(topLeft, bottomRight),
      Offset.zero & overlay.size,
    );
  }

  final int? chosen = await showMenu<int>(
    context: buttonContext,
    position: position,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    color: const Color(0xFF0F172A),
    elevation: 10,
    items: <PopupMenuEntry<int>>[
      PopupMenuItem<int>(
        enabled: false,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: StatefulBuilder(
          builder: (BuildContext ctx, _) {
            return SizedBox(
              width: 204,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Recolor Selection',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: swatches.map((int c) {
                      final bool active = c == initialColor;
                      return InkWell(
                        onTap: () => Navigator.of(ctx).pop(c),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: ink.color(c),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: active ? Colors.white : Colors.white24,
                              width: active ? 2.6 : 1.2,
                            ),
                          ),
                          child: active
                              ? const Icon(
                                  Icons.check,
                                  size: 15,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF38BDF8),
                        side: const BorderSide(color: Colors.white24),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => Navigator.of(ctx).pop(-1),
                      icon: const Icon(Icons.colorize, size: 15),
                      label: const Text(
                        'Custom HSV Color...',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ],
  );

  if (chosen == -1 && buttonContext.mounted) {
    return showColorPickerDialog(
      buttonContext,
      initialColor: initialColor,
      title: 'Custom Recolor',
      ink: ink,
    );
  }
  return chosen;
}
