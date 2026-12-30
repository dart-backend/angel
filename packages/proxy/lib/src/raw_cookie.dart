import 'dart:io';

/// A cookie that is sent as the text of its `Set-Cookie` header.
///
/// [Cookie.fromSetCookieValue] throws for some values that browsers accept,
/// and loses the attributes that it does not know, such as `Partitioned`.
/// Only [name] and [value] are read from the text, and changes are not sent.
class RawCookie implements Cookie {
  final String _text;

  @override
  String name;

  @override
  String value;

  @override
  DateTime? expires;

  @override
  int? maxAge;

  @override
  String? domain;

  @override
  String? path;

  @override
  bool secure = false;

  @override
  bool httpOnly = false;

  @override
  SameSite? sameSite;

  RawCookie._(this._text, this.name, this.value);

  /// The cookie of the `Set-Cookie` header [text].
  factory RawCookie(String text) {
    var pair = text.split(';').first;
    var index = pair.indexOf('=');
    return index == -1
        ? RawCookie._(text, '', pair.trim())
        : RawCookie._(
            text,
            pair.substring(0, index).trim(),
            pair.substring(index + 1).trim(),
          );
  }

  @override
  String toString() => _text;
}
