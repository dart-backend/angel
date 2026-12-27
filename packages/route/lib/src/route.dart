part of 'router.dart';

/// Represents a virtual location within an application.
class Route<T> {
  /// The HTTP method, or `*` for all of them.
  final String method;

  /// The path, as it was given.
  final String path;
  final Map<String, Map<String, dynamic>> _cache = {};
  final RouteDefinition? _routeDefinition;

  /// The handlers to run, in order.
  final List<T> handlers;

  /// The name to look up the route by, if it has one.
  String? name;
  Parser<RouteResult>? _parser;

  /// Creates a route of [path].
  Route(this.path, {required this.method, required this.handlers})
    : _routeDefinition = RouteGrammar.routeDefinition
          .parse(SpanScanner(path.replaceAll(_straySlashes, '')))
          .value {
    if (_routeDefinition?.segments.isNotEmpty != true) {
      _parser = match('').map((r) => RouteResult({}));
    }

    /*
    var result = RouteGrammar.routeDefinition
        .parse(SpanScanner(path.replaceAll(_straySlashes, '')));

    if (result.value != null) {
      
      //throw ArgumentError('[Route] Failed to create route for $path');
      _routeDefinition = result.value;
      if (_routeDefinition.segments.isEmpty) {
        _parser = match('').map((r) => RouteResult({}));
      }
    } else {
      _parser = match('').map((r) => RouteResult({}));
    }
    */
  }

  /// Creates a route at the path of [a] followed by that of [b], with the
  /// method, handlers and name of [b].
  factory Route.join(Route<T> a, Route<T> b) {
    var start = a.path.replaceAll(_straySlashes, '');
    var end = b.path.replaceAll(_straySlashes, '');
    return Route(
      '$start/$end'.replaceAll(_straySlashes, ''),
      method: b.method,
      handlers: b.handlers,
    )..name = b.name;
  }

  //List<T> get handlers => _handlers;

  /// Matches request paths to this route.
  Parser<RouteResult>? get parser => _parser ??= _routeDefinition?.compile();

  /// This route as a single [RegExp], which matches as [parser] does but
  /// faster, or `null` if it cannot be written as one.
  late final _RouteRegExp? _regExp =
      // The parser of a route without segments matches the empty string.
      _routeDefinition?.segments.isNotEmpty == true
      ? _routeDefinition!._compileRegExp()
      : _RouteRegExp(RegExp(''), const []);

  /// Matches this route at the [scanner]'s position, as [parser] does: on
  /// success the scanner is moved past the match. Returns `null`, or an
  /// unsuccessful result, if the route does not match.
  ParseResult<RouteResult>? _parseAt(SpanScanner scanner) {
    var parser = this.parser;
    var compiled = _regExp;
    if (parser == null || compiled == null) {
      return Router._tryParse(parser, scanner);
    }
    return compiled.parse(parser, scanner);
  }

  /// The text that a path must start with to match this route: its leading
  /// constant segments, joined by `/`, as its [parser] matches them exactly.
  /// Checking it first spares the parser of most routes that a path cannot
  /// match, which is most of them.
  late final String _literalPrefix = _literalPrefixOf(_routeDefinition);

  static String _literalPrefixOf(RouteDefinition? definition) {
    var constants = <String>[];
    for (var segment in definition?.segments ?? const <RouteSegment>[]) {
      // Not a subclass, whose text may be matched otherwise.
      if (segment.runtimeType != ConstantSegment) break;
      constants.add((segment as ConstantSegment).text ?? '');
    }
    return constants.join('/');
  }

  @override
  String toString() {
    return '$method $path => $handlers';
  }

  /// A copy of this route with [handlers] instead of its own.
  Route<T> _withHandlers(List<T> handlers) =>
      Route<T>(path, method: method, handlers: handlers)..name = name;

  /// Copies the route, without its [name].
  Route<T> clone() {
    return Route<T>(path, method: method, handlers: handlers)
      .._cache.addAll(_cache);
  }

  /// The path of this route, with its parameters replaced by their values in
  /// [params].
  ///
  /// An optional parameter that is missing is left out, with its slash. Throws
  /// an [ArgumentError] if any other is missing. Wildcards are left out, as
  /// they have no name to give a value by.
  String makeUri(Map<String, dynamic> params) {
    var b = StringBuffer();
    var i = 0;

    if (_routeDefinition != null) {
      for (var seg in _routeDefinition.segments) {
        if (seg is OptionalSegment && !params.containsKey(seg.name)) continue;
        if (i++ > 0) b.write('/');
        if (seg is ConstantSegment) {
          b.write(seg.text);
        } else if (seg is ParameterSegment) {
          b.write(seg._textOf(params));
        } else if (seg is ParsedParameterSegment) {
          b.write(seg.parameter._textOf(params));
        }
      }
    }

    return b.toString();
  }
}

/// The result of matching an individual route.
class RouteResult {
  /// The parsed route parameters.
  final Map<String, dynamic> params;

  /// Optional. An explicit "tail" value to set.
  String? get tail => _tail;

  String? _tail;

  /// Creates a result of the parameters [params].
  RouteResult(this.params, {this._tail});

  void _setTail(String? v) => _tail ??= v;

  /// Adds parameters.
  void addAll(Map<String, dynamic> map) {
    params.addAll(map);
  }
}
