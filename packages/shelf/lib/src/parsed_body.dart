import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:http_parser/http_parser.dart';

/// The body of [req] for a shelf handler, and the headers to change for it, of
/// `null` those to remove.
///
/// It is [RequestContext.body], unless a handler of Angel has parsed that, which
/// can only be read once. A JSON or form body is then written again, in UTF-8, of
/// the parsed data, with the changes that the handlers made to it. Any other
/// parsed body, as of an upload, is one that fails once it is read.
(Object? body, Map<String, String?> headers) bodyOf(RequestContext req) {
  if (!req.hasParsedBody) return (req.body, const {});

  var type = _typeOf(req);
  String text;
  switch (type?.mimeType) {
    case 'application/json':
      try {
        text = json.encode(req.bodyAsObject);
      } on JsonUnsupportedObjectError catch (e) {
        return (_unreadable('cannot be written as JSON again: $e'), const {});
      }
    case 'application/x-www-form-urlencoded':
      text = Uri(queryParameters: _fieldsOf(req)).query;
    case 'multipart/form-data':
      return (
        _unreadable(
          'was multipart/form-data, which cannot be read again. Do not parse it '
          'before the shelf handler',
        ),
        const {},
      );
    default:
      // parseBody has not read it, but a handler that set `bodyAsObject` may
      // have.
      return (
        _unlessRead(req.body, type?.mimeType ?? 'of an unknown type'),
        const {},
      );
  }
  return (
    utf8.encode(text),
    {
      HttpHeaders.contentLengthHeader: null,
      if (type!.parameters.containsKey('charset'))
        HttpHeaders.contentTypeHeader: type
            .change(parameters: {'charset': 'utf-8'})
            .toString(),
    },
  );
}

/// The content type of [req], or `null` if it is malformed.
MediaType? _typeOf(RequestContext req) {
  try {
    return req.contentType;
  } on Exception {
    return null;
  }
}

/// The fields of a form: every value of each, but for one that a handler has
/// changed.
Map<String, Object> _fieldsOf(RequestContext req) {
  var all = req.bodyFieldsAll;
  return {
    for (var MapEntry(:key, :value) in req.bodyAsMap.entries)
      if (all[key] case var values? when values.last == value)
        key: values
      else if (value is Iterable)
        key: [for (var item in value) '$item']
      else if (value != null)
        key: '$value',
  };
}

/// [body], or one that fails with the reason, if a handler has read it.
Stream<List<int>>? _unlessRead(Stream<List<int>>? body, String type) {
  if (body == null) return null;
  var controller = StreamController<List<int>>(sync: true);
  StreamSubscription<List<int>>? source;
  return (controller
        ..onListen = () {
          try {
            source = body.listen(
              controller.add,
              onError: controller.addError,
              onDone: controller.close,
            );
          } on StateError {
            controller
                .addStream(
                  _unreadable(
                    'was $type, which cannot be read again. Do not read it '
                    'before the shelf handler',
                  ),
                )
                .whenComplete(controller.close);
          }
        }
        ..onPause = (() => source?.pause())
        ..onResume = (() => source?.resume())
        ..onCancel = (() => source?.cancel()))
      .stream;
}

Stream<List<int>> _unreadable(String why) => Stream.error(
  StateError('An Angel handler has parsed the body of this request: it $why.'),
);
