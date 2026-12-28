import 'package:flutter/services.dart';
import 'package:meta/meta.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'documents.g.dart';

/// A file the user chose, here or in another app.
@immutable
sealed class PickedDocument {
  const new();
}

/// The file could be read.
final class ReadDocument extends PickedDocument {
  /// Creates the outcome.
  const new(this.bytes, {this.name});

  /// What the file holds.
  final Uint8List bytes;

  /// Its name, when the phone tells it.
  final String? name;
}

/// The file could not be read.
final class UnreadDocument extends PickedDocument {
  /// Creates the outcome.
  const new({this.isTooBig = false});

  /// Whether it is far too big for what Zeni reads.
  final bool isTooBig;
}

/// What comes out of [Documents.save].
enum SaveOutcome {
  /// The files are where the user wants them.
  saved,

  /// The user changed their mind.
  cancelled,

  /// They could not be written there.
  failed,
}

/// The files the user picks and saves, through the channel of `Documents.kt`:
/// Android shows its own list of them, and Zeni knows no other file.
class Documents {
  /// Creates the bridge.
  const new();

  static const _channel = MethodChannel('zeni/documents');
  static const _opened = EventChannel('zeni/documents/opened');

  /// Lets the user pick a file; `null` when they change their mind.
  Future<PickedDocument?> pick() async {
    try {
      final file = await _channel.invokeMapMethod<Object?, Object?>('pick');
      return file == null ? null : _documentOf(file);
    } on PlatformException {
      return const UnreadDocument();
    } on MissingPluginException {
      return const UnreadDocument();
    }
  }

  /// The files that other apps open with Zeni, or share with it; the one that
  /// opened the app comes first.
  Stream<PickedDocument> opened() => _opened
      .receiveBroadcastStream()
      .cast<Map<Object?, Object?>>()
      .map(_documentOf);

  static PickedDocument _documentOf(Map<Object?, Object?> file) =>
      switch (file['bytes']) {
        final Uint8List bytes => ReadDocument(
          bytes,
          name: file['name'] as String?,
        ),
        _ => UnreadDocument(isTooBig: file['error'] == 'too_big'),
      };

  /// Lets the user choose where to keep [files], given by name: one as it is,
  /// several in an archive, in the order of [files]. [name] is the one
  /// proposed.
  Future<SaveOutcome> save(String name, Map<String, Uint8List> files) async {
    try {
      final saved = await _channel.invokeMethod<bool>('save', {
        'name': name,
        // Android would forget the order of a map, and whoever reads the
        // archive takes its first file.
        'files': [
          for (final MapEntry(:key, :value) in files.entries) [key, value],
        ],
      });
      return saved ?? false ? SaveOutcome.saved : SaveOutcome.cancelled;
    } on PlatformException {
      return SaveOutcome.failed;
    } on MissingPluginException {
      return SaveOutcome.failed;
    }
  }
}

@Riverpod(keepAlive: true)
Documents documents(Ref ref) => const Documents();
