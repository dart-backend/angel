import 'dart:io';

/// A cookie that is sent as the text of its `Set-Cookie` header, unless it is
/// changed.
///
/// [Cookie.fromSetCookieValue] throws for some values that browsers accept,
/// and loses the attributes that it does not know, such as `Partitioned`,
/// which this keeps if another one is changed.
///
/// What is set is checked as that of a [Cookie] is, so that it cannot add
/// attributes: a [FormatException] is thrown for a `;`, among others.
class RawCookie implements Cookie {
  final String _text;

  String _name, _value;
  DateTime? _expires;
  int? _maxAge;
  String? _domain, _path;
  bool _secure = false, _httpOnly = false;
  SameSite? _sameSite;

  /// The attributes that are not one of the fields.
  final List<String> _others = [];
  bool _isChanged = false;

  RawCookie._(this._text, this._name, this._value);

  /// The cookie of the `Set-Cookie` header [text].
  factory RawCookie(String text) {
    var parts = text.split(';');
    var (name, value) = _split(parts.first);
    var cookie = value == null
        ? RawCookie._(text, '', name)
        : RawCookie._(text, name, value);
    parts.skip(1).forEach(cookie._addAttribute);
    return cookie;
  }

  static (String, String?) _split(String pair) {
    var index = pair.indexOf('=');
    return index == -1
        ? (pair.trim(), null)
        : (pair.substring(0, index).trim(), pair.substring(index + 1).trim());
  }

  void _addAttribute(String attribute) {
    var (name, value) = _split(attribute);
    switch (name.toLowerCase()) {
      case 'expires' when _dateOf(value) != null:
        _expires = _dateOf(value);
      case 'max-age' when int.tryParse(value ?? '') != null:
        _maxAge = int.parse(value!);
      case 'domain':
        _domain = value;
      case 'path':
        _path = value;
      case 'secure':
        _secure = true;
      case 'httponly':
        _httpOnly = true;
      case 'samesite' when _sameSiteOf(value) != null:
        _sameSite = _sameSiteOf(value);
      default:
        if (name.isNotEmpty) _others.add(attribute.trim());
    }
  }

  /// Removes an attribute that could not be parsed, and is now set: a browser
  /// may understand it, and uses the last one.
  void _dropOther(String name) => _others.removeWhere(
    (attribute) => _split(attribute).$1.toLowerCase() == name,
  );

  static void _checkAttribute(String name, String? value) {
    var index = value?.indexOf(_notInAttribute) ?? -1;
    if (index != -1) {
      throw FormatException('Invalid character in cookie $name', value, index);
    }
  }

  /// As `dart:io` checks a path; it does not check a domain.
  static final RegExp _notInAttribute = RegExp(r'[^\x20-\x7e]|;');

  static DateTime? _dateOf(String? value) {
    try {
      return value == null ? null : HttpDate.parse(value);
    } on HttpException {
      return null;
    }
  }

  static SameSite? _sameSiteOf(String? value) => switch (value?.toLowerCase()) {
    'lax' => SameSite.lax,
    'strict' => SameSite.strict,
    'none' => SameSite.none,
    _ => null,
  };

  @override
  String get name => _name;
  @override
  set name(String name) {
    if (name != _name) Cookie(name, '');
    _name = name;
    _isChanged = true;
  }

  @override
  String get value => _value;
  @override
  set value(String value) {
    if (value != _value) Cookie('a', value);
    _value = value;
    _isChanged = true;
  }

  @override
  DateTime? get expires => _expires;
  @override
  set expires(DateTime? expires) {
    _expires = expires;
    _dropOther('expires');
    _isChanged = true;
  }

  @override
  int? get maxAge => _maxAge;
  @override
  set maxAge(int? maxAge) {
    _maxAge = maxAge;
    _dropOther('max-age');
    _isChanged = true;
  }

  @override
  String? get domain => _domain;
  @override
  set domain(String? domain) {
    if (domain != _domain) _checkAttribute('domain', domain);
    _domain = domain;
    _isChanged = true;
  }

  @override
  String? get path => _path;
  @override
  set path(String? path) {
    if (path != _path) _checkAttribute('path', path);
    _path = path;
    _isChanged = true;
  }

  @override
  bool get secure => _secure;
  @override
  set secure(bool secure) {
    _secure = secure;
    _isChanged = true;
  }

  @override
  bool get httpOnly => _httpOnly;
  @override
  set httpOnly(bool httpOnly) {
    _httpOnly = httpOnly;
    _isChanged = true;
  }

  @override
  SameSite? get sameSite => _sameSite;
  @override
  set sameSite(SameSite? sameSite) {
    _sameSite = sameSite;
    _dropOther('samesite');
    _isChanged = true;
  }

  @override
  String toString() {
    if (!_isChanged) return _text;
    return [
      '$_name=$_value',
      if (_expires case var expires?) 'Expires=${HttpDate.format(expires)}',
      if (_maxAge case var maxAge?) 'Max-Age=$maxAge',
      if (_domain case var domain?) 'Domain=$domain',
      if (_path case var path?) 'Path=$path',
      if (_secure) 'Secure',
      if (_httpOnly) 'HttpOnly',
      if (_sameSite case var sameSite?) 'SameSite=${sameSite.name}',
      ..._others,
    ].join('; ');
  }
}
