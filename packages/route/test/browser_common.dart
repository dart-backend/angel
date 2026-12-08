import 'dart:js_interop';

import 'package:web/web.dart';

/// Waits until [condition] holds, for up to [timeout].
Future<void> until(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) {
      throw StateError('Timed out after $timeout: $condition.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Lets the events of a test arrive, as the routers fire them
/// asynchronously, before the next test begins.
Future<void> settle() =>
    Future<void>.delayed(const Duration(milliseconds: 100));

/// Links of the page, added before a router prepares them.
class Links {
  late final HTMLAnchorElement routed = _add('/b/a');

  late final HTMLAnchorElement external = _add('/a')..rel = 'external';
  late final HTMLAnchorElement newTab = _add('/a')..target = '_blank';
  late final HTMLAnchorElement download = _add('/a')
    ..setAttribute('download', '');
  late final HTMLAnchorElement missing = _add('/missing');

  /// Whether a router took a click: the page stops every click after the
  /// links' own listeners, so that no link leaves the test's page.
  bool? _routed;

  Links() {
    for (final link in [routed, external, newTab, download, missing]) {
      link.textContent = 'a link to ${link.getAttribute('href')}';
    }
    document.addEventListener(
      'click',
      ((Event event) {
        _routed = event.defaultPrevented;
        event.preventDefault();
      }).toJS,
    );
  }

  static HTMLAnchorElement _add(String href) =>
      document.body!.appendChild(HTMLAnchorElement()..href = href)
          as HTMLAnchorElement;

  /// Clicks [link], and tells whether a router routed the click.
  bool click(HTMLAnchorElement link) {
    _routed = null;
    link.click();
    return _routed!;
  }
}
