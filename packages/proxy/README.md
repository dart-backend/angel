# Angel3 Proxy

![Pub Version (including pre-releases)](https://img.shields.io/pub/v/angel3_proxy?include_prereleases)
[![Null Safety](https://img.shields.io/badge/null-safety-brightgreen)](https://dart.dev/null-safety)
[![Discord](https://img.shields.io/discord/1060322353214660698)](https://discord.gg/3X6bxTUdCM)
[![License](https://img.shields.io/github/license/dart-backend/angel)](https://github.com/dart-backend/angel/tree/master/packages/proxy/LICENSE)

Angel3 middleware to forward requests to another server (i.e. `webdev serve`). Also supports WebSockets.

## Installation

In your `pubspec.yaml`:

```yaml
dependencies:
  angel3_proxy: ^10.2.0
```

## Usage

```dart
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_proxy/angel3_proxy.dart';

void main() async {
  var app = Angel();

  // Forward requests instead of serving statically.
  // You can also pass a URI, instead of a string.
  var proxy = Proxy('http://localhost:3000');

  // handle all methods (GET, POST, ...)
  app.fallback(proxy.handleRequest);
}
```

You can also restrict the proxy to serving only from a specific root:

```dart
Proxy(baseUrl, publicPath: '/remote');
```

Also, you can map requests to a root path on the remote server:

```dart
Proxy(baseUrl.replace(path: '/path'));
```

If the remote server cannot be reached, or does not answer within `timeout`, if you set one, the next handlers run, for HTTP requests and for WebSockets. Pass `recoverFromDead: false` to answer with a `502 Bad Gateway`, or a `504 Gateway Timeout`, instead:

```dart
Proxy(baseUrl, recoverFromDead: false, timeout: Duration(seconds: 30));
```

A `404` of the remote server runs the next handlers too, unless you pass `recoverFrom404: false`.

### Requests

The path, query, headers and body of a request are sent on. For a single-page app, `pushState` serves a file of the remote server for any other path:

```dart
app.fallback(proxy.handleRequest);
app.fallback(proxy.pushState('index.html', accepts: ['text/html']));
```

* **Body size:** a body over `req.maxBodySize`, 10 MB by default, is a `413`. Set it before the proxy runs to forward larger ones:

  ```dart
  app.post('/upload', (req, res) {
    req.maxBodySize = 100 * 1024 * 1024;
    return proxy.handleRequest(req, res);
  });
  ```

* **Memory:** a body is kept in memory while it is sent, for the next handlers. Pass both `recoverFromDead: false` and `recoverFrom404: false` to only stream it.
* **Parsed bodies:** run the proxy before any handler that parses the body. If one was parsed, JSON and URL-encoded forms are encoded again, and any other type, such as `multipart/form-data`, is an error.
* **Next handlers:** if they run after the body was sent, as for a `404`, it is already parsed: use `req.bodyAsMap`, `req.bodyAsObject` or `req.uploadedFiles`. The stream `req.body` cannot be read again, and `req.bodyFieldsAll` is empty. A body that cannot be parsed is a `400` then. Another proxy among them sends the body as it came, or with the changes that a handler made to parsed JSON or a URL-encoded form.

### Forwarded headers

The remote server gets the address of the client in `X-Forwarded-For`, after any that the client sent, and the host, port and scheme it used in `X-Forwarded-Host`, `X-Forwarded-Port` and `X-Forwarded-Proto`. A client's own values of those three are not sent on, nor are `Forwarded`, `X-Real-IP` and other `X-Forwarded-*` headers. If the client sends an `X-Forwarded-Proto`, the scheme is left out, as it cannot be told.

If your app is only reached through another proxy that sets these headers, such as one that ends TLS, keep them:

```dart
Proxy(baseUrl, trustForwardedHeaders: true);
```

### Responses

Redirects are sent to the client, not followed. A `Location` under `baseUrl` is changed to the path that the proxy serves it at. Responses without a length, such as server-sent events, are sent as they come, unless the response is buffered with `res.useBuffer()`.

### WebSockets

The query, headers and subprotocols of the client are sent on, and close codes and reasons are passed on, both ways.
