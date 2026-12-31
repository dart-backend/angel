import 'dart:io';

import 'package:angel3_proxy/src/raw_cookie.dart';
import 'package:test/test.dart';

void main() {
  test('is sent as it came', () {
    for (var text in [
      'a="b c"; path=/;Partitioned; Expires=whenever',
      'a={"k":1}',
      'novalue',
      'a=b=c; Max-Age=x',
    ]) {
      expect(RawCookie(text).toString(), text);
    }
  });

  test('has its attributes', () {
    var cookie = RawCookie(
      'a=b=c; expires=Sun, 06 Nov 1994 08:49:37 GMT; Max-Age=5; '
      'domain=x.example; PATH=/p; secure; HttpOnly; samesite=lax',
    );
    expect(cookie.name, 'a');
    expect(cookie.value, 'b=c');
    expect(cookie.expires, DateTime.utc(1994, 11, 6, 8, 49, 37));
    expect(cookie.maxAge, 5);
    expect(cookie.domain, 'x.example');
    expect(cookie.path, '/p');
    expect(cookie.secure, isTrue);
    expect(cookie.httpOnly, isTrue);
    expect(cookie.sameSite, SameSite.lax);
  });

  test('drops an attribute that it cannot parse once it is changed', () {
    const text =
        'a=b; Expires=Wed, 21-Oct-2026 07:28:00 GMT; Max-Age=x; SameSite=y; '
        'Partitioned';
    var cookie = RawCookie(text)
      ..expires = DateTime.utc(2030)
      ..maxAge = 5
      ..sameSite = SameSite.lax;
    expect(
      cookie.toString(),
      'a=b; Expires=Tue, 01 Jan 2030 00:00:00 GMT; Max-Age=5; SameSite=Lax; '
      'Partitioned',
    );
    cookie = RawCookie(text)
      ..expires = null
      ..maxAge = null
      ..sameSite = null;
    expect(cookie.toString(), 'a=b; Partitioned');
  });

  test('takes no value that adds an attribute', () {
    var cookie = RawCookie('a=b; Path=/');
    for (var set in <void Function(String text)>[
      (text) => cookie.name = text,
      (text) => cookie.value = text,
      (text) => cookie.domain = text,
      (text) => cookie.path = text,
    ]) {
      for (var text in ['x; Domain=evil.example', 'x\r\nX-Evil: 1', 'é']) {
        expect(() => set(text), throwsFormatException, reason: text);
      }
    }
    expect(cookie.toString(), 'a=b; Path=/');

    cookie
      ..name = 'c'
      ..value = '"d"'
      ..domain = 'x.example'
      ..path = '/p';
    expect(cookie.toString(), 'c="d"; Domain=x.example; Path=/p');
  });

  test('takes the value that it has, whatever that is', () {
    var cookie = RawCookie('a b="c d"; Path=/');
    cookie
      ..name = cookie.name
      ..value = cookie.value
      ..secure = true;
    expect(cookie.toString(), 'a b="c d"; Path=/; Secure');
  });

  test('keeps the other attributes when one is changed', () {
    var cookie =
        RawCookie('a="b c"; Path=/; SameSite=None; Partitioned; Expires=x')
          ..secure = true
          ..path = '/p';
    expect(
      cookie.toString(),
      'a="b c"; Path=/p; Secure; SameSite=None; Partitioned; Expires=x',
    );
  });
}
