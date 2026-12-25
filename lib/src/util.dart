import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/load_store.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/data/storage.dart';
import 'package:stickers/src/dialogs/app_dialog.dart';
import 'package:stickers/src/dialogs/error_dialog.dart';
import 'package:stickers/src/dialogs/progress_dialog.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pack_issues.dart';
import 'package:whatsapp_stickers_plus/exceptions.dart';
import 'package:whatsapp_stickers_plus/whatsapp_stickers.dart';

int counter = 0;

/// Generates an UID based on current time.
/// Hacky but should work
String uid() {
  return sha256
      .convert(utf8.encode("${counter++}#${DateTime.timestamp().microsecondsSinceEpoch}"))
      .toString()
      .substring(0, 16);
}

bool isValidURL(String input) {
  final url = Uri.tryParse(input);
  if (url == null) return false;
  if (url.scheme != "http" && url.scheme != "https") return false;
  if (url.host.isEmpty) return false;
  return url.isAbsolute;
}

String? titleValidator(String? value, BuildContext context) {
  if (value == null || value.isEmpty) {
    return AppLocalizations.of(context)!.pleaseEnterTitle;
  }
  if (value.length > WhatsappStickerLimits.maxTextLength) {
    return AppLocalizations.of(context)!.titleTooLong(WhatsappStickerLimits.maxTextLength);
  }
  return null;
}

String? authorValidator(String? value, BuildContext context) {
  if (value == null || value.isEmpty) {
    return AppLocalizations.of(context)!.pleaseEnterAuthor;
  }
  if (value.length > WhatsappStickerLimits.maxTextLength) {
    return AppLocalizations.of(context)!.authorTooLong(WhatsappStickerLimits.maxTextLength);
  }
  return null;
}

extension DirectoryCopy on Directory {
  Future<void> copy(String targetPath) async {
    await Directory(targetPath).create(recursive: true);
    final String sourcePath = absolute.path;
    await for (final item in list(recursive: true)) {
      String relativePath = item.path.replaceFirst(sourcePath, '');
      if (relativePath.startsWith(Platform.pathSeparator)) {
        relativePath = relativePath.substring(1);
      }
      final String newPath = '$targetPath${Platform.pathSeparator}$relativePath';
      if (item is Directory) {
        await Directory(newPath).create(recursive: true);
      } else if (item is File) {
        await item.copy(newPath);
      }
    }
  }
}

/// Whether a pack is in WhatsApp after sending it.
enum SendResult { added, cancelled, failed }

/// Sends [pack] to WhatsApp, which asks the user to confirm. The result comes with what is wrong if it failed.
Future<(SendResult, String?)> _trySendToWhatsapp(StickerPack pack, AppLocalizations l10n) async {
  final String message;
  // It can be edited meanwhile.
  final version = pack.imageDataVersion;
  try {
    await pack.sendToWhatsapp();
    settings.setSentVersion(pack.id, version);
    return (SendResult.added, null);
  } on WhatsappStickersAlreadyAddedException {
    // Not really an error
    settings.setSentVersion(pack.id, version);
    return (SendResult.added, null);
  } on WhatsappStickersCancelledException {
    // The user decided to cancel - no need to inform
    return (SendResult.cancelled, null);
  } on WhatsappStickersInvalidPackException catch (e) {
    debugPrint(e.toString());
    message = describePackIssues(l10n, e.issues);
  } on WhatsappStickersNotInstalledException {
    message = l10n.whatsappNotInstalled;
  } on WhatsappStickersRejectedException catch (e) {
    debugPrint(e.toString());
    final reason = e.isGeneric ? l10n.whatsappRejectedPackUnknown : l10n.whatsappRejectedPack(e.cause!);
    // The minimum is set by WhatsApp's servers, so it can't be checked beforehand
    message = pack.stickers.length < 3 ? "$reason\n\n${l10n.whatsappMayNeed3Stickers}" : reason;
  } on PlatformException catch (e, st) {
    debugPrint("$e\n$st");
    message = e.message ?? e.code;
  } catch (e, st) {
    debugPrint("$e\n$st");
    message = e.toString();
  }
  return (SendResult.failed, message);
}

/// Sends [pack] to WhatsApp, and explains what is wrong if that isn't possible.
Future<void> sendToWhatsapp(StickerPack pack) async {
  final l10n = AppLocalizations.of(navigatorKey.currentContext!)!;
  final (_, message) = await _trySendToWhatsapp(pack, l10n);
  final context = navigatorKey.currentContext;
  if (message == null || context == null || !context.mounted) return;
  showDialog(
    context: context,
    builder: (_) => ErrorDialog(title: l10n.couldnTAddStickerPack, message: message),
  );
}

const _whatsappChannel = MethodChannel("whatsapp_stickers_plus");

/// Whether WhatsApp has [pack] as it is now.
Future<bool> _isUpToDateInWhatsapp(StickerPack pack) async {
  if (settings.sentVersion(pack.id) != pack.imageDataVersion) return false;
  try {
    return await _whatsappChannel.invokeMethod<bool>("isStickerPackInstalled", {"identifier": pack.id}) ?? false;
  } catch (e) {
    debugPrint("Couldn't check if ${pack.id} is in WhatsApp: $e");
    return false;
  }
}

/// Sends [toSend] to WhatsApp one after the other, as it only takes one at a time, until the user cancels one.
///
/// Doing it again continues with the rest, as packs that WhatsApp already has are skipped.
Future<void> sendPacksToWhatsapp(BuildContext context, List<StickerPack> toSend) async {
  final l10n = AppLocalizations.of(context)!;
  final isConfirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AppDialog(
      title: Text(l10n.addToWhatsapp),
      content: Text(l10n.addPacksDescription),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
        ElevatedButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l10n.add)),
      ],
    ),
  );
  if (isConfirmed != true) return;

  var added = 0;
  final failures = <String>[];
  for (final pack in toSend) {
    if (await _isUpToDateInWhatsapp(pack)) {
      added++;
      continue;
    }
    final (result, message) = await _trySendToWhatsapp(pack, l10n);
    if (result == SendResult.cancelled) break;
    if (result == SendResult.added) added++;
    if (message != null) {
      failures.add("${pack.title}: $message");
      // It would be the same for all of them.
      if (message == l10n.whatsappNotInstalled) break;
    }
  }
  final currentContext = navigatorKey.currentContext;
  if (currentContext == null || !currentContext.mounted) return;
  final summary = l10n.packsAddedToWhatsapp(added, toSend.length);
  if (failures.isEmpty) {
    ScaffoldMessenger.of(currentContext).showSnackBar(SnackBar(content: Text(summary)));
  } else {
    showDialog(
      context: currentContext,
      builder: (_) => ErrorDialog(title: summary, message: failures.join("\n\n")),
    );
  }
}

/// Removes [toRemove] from WhatsApp after asking the user, but keeps them in the app. Returns whether that was done.
Future<bool> removePacksFromWhatsapp(BuildContext context, List<StickerPack> toRemove) async {
  final l10n = AppLocalizations.of(context)!;
  final isConfirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AppDialog(
      title: Text(l10n.removeFromWhatsapp),
      content: Text(l10n.removeFromWhatsappDescription),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
        ElevatedButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l10n.confirm)),
      ],
    ),
  );
  if (isConfirmed != true) return false;
  var message = l10n.packsRemovedFromWhatsapp;
  try {
    for (final pack in toRemove) {
      await WhatsappStickers.removeStickerPack(pack.id);
      // So that it isn't skipped when it's added again.
      settings.setSentVersion(pack.id, null);
    }
  } catch (e) {
    debugPrint("Couldn't remove packs from WhatsApp: $e");
    message = "$e";
  }
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  return true;
}

/// Closes the page or dialog that contains [context], and what is above it.
///
/// Returns false if it's already being closed, after which nothing else must be closed either. This happens when
/// something is shared with the app, which goes back to the home page.
bool closeRoute(BuildContext context, [Object? result]) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return false;
  Navigator.of(context)
    ..popUntil((other) => other == route)
    ..pop(result);
  return true;
}

/// Runs [export] and reports the outcome with a snackbar, or an error dialog if it throws.
Future<void> exportWithFeedback(BuildContext context, Future<bool> Function() export) async {
  try {
    final success = await export();
    if (success && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.exportComplete),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  } catch (e) {
    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (context) => ErrorDialog(
        title: AppLocalizations.of(context)!.couldntExportSticker,
        message: e.toString(),
      ),
    );
  }
}

/// Imports the packs in the files at [paths] behind a progress dialog, then reports what was added with a snackbar.
///
/// Files that can't be imported are reported with a dialog. All of them are deleted if they are temporary.
Future<void> importPacksWithProgress(NavigatorState navigator, List<String> paths) async {
  final imported = <StickerPack>[];
  for (final path in paths) {
    try {
      if (!navigator.mounted) return;
      if (!isSupportedPack(path)) {
        await showUnsupportedFormatDialog(navigator.context);
        continue;
      }
      imported.addAll(
        await runWithProgress(
          navigator,
          title: AppLocalizations.of(navigator.context)!.importing,
          task: (onProgress) => importPack(File(path), onProgress: onProgress),
        ),
      );
      homeState?.update();
    } catch (e, st) {
      debugPrint("Couldn't import $path: $e\n$st");
      // Some packs of the file may have been added.
      homeState?.update();
      if (!navigator.mounted) return;
      await showDialog<void>(
        context: navigator.context,
        builder: (context) => ErrorDialog(
          title: AppLocalizations.of(context)!.couldntImportPack,
          message: AppLocalizations.of(context)!.checkPack,
        ),
      );
    } finally {
      await deleteTemporaryFile(path);
    }
  }
  if (imported.isEmpty || !navigator.mounted) return;
  ScaffoldMessenger.of(navigator.context).showSnackBar(
    SnackBar(
      content: Text(
        AppLocalizations.of(navigator.context)!.packsImported(imported.length, imported.first.title),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

/// Zips [packs] behind a progress dialog, then opens the share sheet.
Future<void> exportPacksWithProgress(
  BuildContext context,
  List<StickerPack> packs, {
  required bool includeEditData,
}) async {
  if (packs.isEmpty) return;
  await exportWithFeedback(
    context,
    () => withExportDirectory((exportDir) async {
      final zip = await runWithProgress(
        Navigator.of(context, rootNavigator: true),
        title: AppLocalizations.of(context)!.exporting,
        task: (onProgress) =>
            createPacksZip(packs, exportDir, includeEditData: includeEditData, onProgress: onProgress),
      );
      await SharePlus.instance.share(ShareParams(files: [XFile(zip.path)]));
      return true;
    }),
  );
}

/// Converts [stickers] to [format] behind a progress dialog, then opens the share sheet.
Future<void> exportStickersWithProgress(
  BuildContext context,
  List<Sticker> stickers,
  StickerFormat format, {
  String? packTitle,
}) async {
  await withExportDirectory((exportDir) async {
    final List<XFile> files;
    try {
      files = await runWithProgress(
        Navigator.of(context, rootNavigator: true),
        title: AppLocalizations.of(context)!.exporting,
        task: (onProgress) => convertStickers(
          stickers,
          exportDir,
          format: format,
          packTitle: packTitle,
          onProgress: (progress, current) =>
              onProgress(progress, stickers.length > 1 ? "$current/${stickers.length}" : null),
        ),
      );
    } catch (e, st) {
      debugPrint("Sticker export failed: $e");
      debugPrintStack(stackTrace: st);
      if (!context.mounted) return;
      showDialog(
        context: context,
        builder: (context) => ErrorDialog(
          title: AppLocalizations.of(context)!.couldntExportSticker,
          message: e.toString(),
        ),
      );
      return;
    }
    if (files.isEmpty || !context.mounted) return;
    await exportWithFeedback(context, () async {
      await SharePlus.instance.share(ShareParams(files: files));
      return true;
    });
  });
}

int colCount(double width) {
  if (width < 500) {
    return 3;
  } else if (width < 800) {
    return 6;
  } else {
    return 9;
  }
}

const Set<String> supportedVideoExtensions = {
  'mp4',
  'm4v',
  'mov',
  'mkv',
  'webm',
  '3gp',
  'avi',
};

const Set<String> supportedImageExtensions = {
  'png',
  'jpg',
  'jpeg',
  'webp',
  'bmp',
  'gif',
};

const Set<String> supportedPackExtensions = {
  'zip',
  'wastickers',
  'stickify',
};

bool _hasExtension(String filePath, Set<String> extensions) {
  final parts = filePath.toLowerCase().split('.');
  return parts.length >= 2 && extensions.contains(parts.last);
}

bool isSupportedVideo(String filePath) => _hasExtension(filePath, supportedVideoExtensions);

bool isSupportedImage(String filePath) => _hasExtension(filePath, supportedImageExtensions);

bool isGif(String filePath) => _hasExtension(filePath, const {'gif'});

bool isSupportedPack(String filePath) => _hasExtension(filePath, supportedPackExtensions);

Future<void> showUnsupportedFormatDialog(BuildContext context) {
  return showDialog(
    context: context,
    builder: (context) => ErrorDialog(
      title: AppLocalizations.of(context)!.unrecognizedFormat,
      message: AppLocalizations.of(context)!.checkIfFileValid,
    ),
  );
}

/// Deletes [toDelete], and offers to undo it for a few seconds before their files are gone.
///
/// They are removed from [packs] right away.
Future<void> deletePacksWithUndo(BuildContext context, List<StickerPack> toDelete) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context)!;
  final trashed = await trashPacks(toDelete);
  _offerUndo(
    messenger,
    l10n.packsDeleted(trashed.length),
    l10n.undo,
    undo: () async {
      for (final pack in trashed) {
        await pack.restore();
      }
      homeState?.update();
    },
    delete: () async {
      for (final pack in trashed) {
        await pack.delete();
      }
    },
  );
}

/// Deletes the stickers at [indices] of [pack], and offers to undo it for a few seconds before their files are gone.
///
/// They are removed from the pack right away.
Future<void> deleteStickersWithUndo(
  BuildContext context,
  StickerPack pack,
  List<int> indices, {
  VoidCallback? onRestored,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context)!;
  final trashed = await trashStickers(pack, indices);
  _offerUndo(
    messenger,
    l10n.stickersDeleted(trashed.count),
    l10n.undo,
    undo: () async {
      await trashed.restore();
      onRestored?.call();
      homeState?.update();
    },
    delete: trashed.delete,
  );
}

void _offerUndo(
  ScaffoldMessengerState messenger,
  String message,
  String label, {
  required Future<void> Function() undo,
  required Future<void> Function() delete,
}) {
  if (!messenger.mounted) {
    delete();
    return;
  }
  // Replaces the previous one, whose files are then deleted.
  messenger.removeCurrentSnackBar();
  messenger
      .showSnackBar(
        SnackBar(
          content: Text(message),
          persist: false,
          action: SnackBarAction(label: label, onPressed: () {}),
        ),
      )
      .closed
      .then((reason) => reason == SnackBarClosedReason.action ? undo() : delete());
}
