import 'dart:convert';
import 'artwork.dart';

/// Only edit parameters change within one document. Keep the large source
/// buffer outside the undo stack.
class EditStack {
  final _past = <String>[], _future = <String>[];
  String _current = '', _clean = '';
  String? _group;
  bool get canUndo => _past.isNotEmpty;
  bool get canRedo => _future.isNotEmpty;
  bool get changed => _current != _clean;
  void markClean() => _clean = _current;
  void endGroup() => _group = null;

  void reset(Artwork art, {bool modified = false}) {
    _past.clear();
    _future.clear();
    endGroup();
    _current = jsonEncode(art);
    _clean = modified ? '' : _current;
  }

  void record(Artwork art, String? group) {
    final next = jsonEncode(art);
    if (next == _current) return;
    if (group == null || group != _group) {
      _past.add(_current);
      if (_past.length > 60) _past.removeAt(0);
    }
    _current = next;
    _group = group;
    _future.clear();
  }

  Artwork step(Artwork art, {required bool forward}) {
    final from = forward ? _future : _past;
    final to = forward ? _past : _future;
    endGroup();
    to.add(_current);
    _current = from.removeLast();
    return Artwork.fromJson(jsonDecode(_current), art.bytes);
  }
}
