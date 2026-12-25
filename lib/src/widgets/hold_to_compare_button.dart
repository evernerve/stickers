import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';

/// Calls [onChanged] with true while it's held, to show how something was before.
class HoldToCompareButton extends StatelessWidget {
  const HoldToCompareButton({super.key, required this.onChanged});

  /// Null to disable it.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      enabled: onChanged != null,
      label: AppLocalizations.of(context)!.holdToCompare,
      child: Listener(
        onPointerDown: onChanged == null ? null : (_) => onChanged(true),
        onPointerUp: onChanged == null ? null : (_) => onChanged(false),
        onPointerCancel: onChanged == null ? null : (_) => onChanged(false),
        // Only shows that it's pressed. A tooltip would be shown while it's held.
        child: InkResponse(
          onTap: onChanged == null
              ? null
              : () => ScaffoldMessenger.of(context)
                  ..removeCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      duration: const Duration(seconds: 2),
                      content: Text(AppLocalizations.of(context)!.holdToCompare),
                    ),
                  ),
          onLongPress: onChanged == null ? null : () {},
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Icon(Icons.compare, color: onChanged == null ? theme.disabledColor : theme.colorScheme.onSurface),
          ),
        ),
      ),
    );
  }
}
