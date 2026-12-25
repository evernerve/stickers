import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/crop_shape.dart';

/// Lets the user choose the shape of a crop.
class CropShapeButton extends StatelessWidget {
  const CropShapeButton({super.key, required this.shape, required this.onChanged});

  final CropShape shape;

  /// Null to disable it.
  final ValueChanged<CropShape>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return PopupMenuButton<CropShape>(
      tooltip: l10n.shape,
      enabled: onChanged != null,
      initialValue: shape,
      onSelected: onChanged,
      icon: Icon(shape == CropShape.rectangle ? Icons.interests_outlined : shape.icon),
      itemBuilder: (context) => [
        for (final value in CropShape.values)
          PopupMenuItem(
            value: value,
            child: Row(children: [Icon(value.icon), const SizedBox(width: 12), Text(value.label(l10n))]),
          ),
      ],
    );
  }
}
