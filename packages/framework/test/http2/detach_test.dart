import 'dart:async';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http2.dart';
import 'package:http2/transport.dart';
import 'package:test/test.dart';

/// Larger than the initial flow-control window, 65535 bytes, so that some
/// of it is still queued when the handler fails.
final _body = List<int>.filled(300000, 120);

/// A stream of no connection, which drops what is sent on it.
class _FakeStream extends ServerTransportStream {
  @override
  final StreamSink<StreamMessage> outgoingMessages =
      StreamController<StreamMessage>()..stream.drain<void>();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Angel app;
  late AngelHttp2 http2;
  late int port;

  setUp(() async {
    app = Angel();
    var ctx = SecurityContext()
      ..useCertificateChain('dev.pem')
      ..usePrivateKey('dev.key', password: 'dartdart')
      ..setAlpnProtocols(['h2'], true);
    http2 = AngelHttp2(app, ctx);
    port = (await http2.startServer()).port;
  });

  tearDown(() => http2.close());

  /// The status of a GET of [path], the length of its body, and the error
  /// that ended it, if one did.
  Future<(String?, int, Object?)> get(String path) async {
    var socket = await SecureSocket.connect(
      '127.0.0.1',
      port,
      onBadCertificate: (_) => true,
      supportedProtocols: ['h2'],
    );
    var connection = ClientTransportConnection.viaSocket(socket);
    try {
      var stream = connection.makeRequest([
        Header.ascii(':authority', 'localhost'),
        Header.ascii(':method', 'GET'),
        Header.ascii(':path', path),
        Header.ascii(':scheme', 'https'),
      ], endStream: true);
      String? status;
      var length = 0;
      Object? error;
      try {
        await for (var message in stream.incomingMessages.timeout(
          const Duration(seconds: 3),
        )) {
          if (message is DataStreamMessage) length += message.bytes.length;
          if (message is HeadersStreamMessage) {
            for (var header in message.headers) {
              if (String.fromCharCodes(header.name) == ':status') {
                status = String.fromCharCodes(header.value);
              }
            }
          }
        }
      } catch (e) {
        error = e;
      }
      return (status, length, error);
    } finally {
      await connection.terminate();
    }
  }

  ServerTransportStream detach(ResponseContext res) =>
      (res as Http2ResponseContext).detach();

  /// Sends the headers and a part of [_body], then the rest later.
  Future<void> sendInParts(ServerTransportStream stream) async {
    stream
      ..sendHeaders([Header.ascii(':status', '200')])
      ..sendData(_body.sublist(0, 10));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    stream.sendData(_body.sublist(10), endStream: true);
  }

  test('a detached response whose handler returns true is left to it, and no '
      'handler runs after it', () async {
    app.get('/true', (req, res) {
      unawaited(sendInParts(detach(res)));
      return true;
    });
    app.fallback((req, res) => throw AngelHttpException.notFound());
    expect(await get('/true'), ('200', _body.length, null));
  });

  test('a response detached just after an error of what its handler left '
      'running is left to the handler', () async {
    app.get('/stray', (req, res) async {
      scheduleMicrotask(() => throw StateError('A stray error.'));
      await Future<void>.value();
      await Future<void>.value();
      await sendInParts(detach(res));
    });
    expect(await get('/stray'), ('200', _body.length, null));
  });

  group('a detached response whose handler fails', () {
    test('finishes sending, once the handler closed it', () async {
      app.get('/closed', (req, res) {
        var stream = detach(res)
          ..sendHeaders([Header.ascii(':status', '200')])
          ..sendData(_body);
        unawaited(stream.outgoingMessages.close());
        throw StateError('Failed after closing.');
      });
      expect(await get('/closed'), ('200', _body.length, null));
    });

    test('finishes sending, once the handler closed it, though it fails '
        'later', () async {
      app.get('/later', (req, res) async {
        var stream = detach(res)
          ..sendHeaders([Header.ascii(':status', '200')])
          ..sendData(_body);
        unawaited(stream.outgoingMessages.close());
        await Future<void>.delayed(const Duration(milliseconds: 50));
        throw StateError('Failed after closing.');
      });
      expect(await get('/later'), ('200', _body.length, null));
    });

    test('finishes sending, once the handler sent the end of it', () async {
      app.get('/ended', (req, res) {
        detach(res)
          ..sendHeaders([Header.ascii(':status', '200')])
          ..sendData(_body, endStream: true);
        throw StateError('Failed after ending.');
      });
      expect(await get('/ended'), ('200', _body.length, null));
    });

    test('finishes sending, once the handler added a message that ends '
        'it', () async {
      app.get('/message', (req, res) {
        detach(res)
          ..sendHeaders([Header.ascii(':status', '200')])
          ..sendData(_body)
          ..outgoingMessages.add(DataStreamMessage(const [], endStream: true));
        throw StateError('Failed after ending.');
      });
      expect(await get('/message'), ('200', _body.length, null));
    });

    test('finishes sending, once the handler added a stream that ends it, '
        'behind data that flow control holds', () async {
      app.get('/adding', (req, res) {
        var stream = detach(res)
          ..sendHeaders([Header.ascii(':status', '200')])
          ..sendData(_body);
        unawaited(
          stream.outgoingMessages.addStream(
            Stream.value(DataStreamMessage(const [], endStream: true)),
          ),
        );
        throw StateError('Failed after ending.');
      });
      expect(await get('/adding'), ('200', _body.length, null));
    });

    test('finishes sending, once the handler ended it through '
        'rawResponse', () async {
      app.get('/raw', (req, res) {
        var r = res as Http2ResponseContext;
        r.detach();
        r.rawResponse
          ..sendHeaders([Header.ascii(':status', '200')])
          ..sendData(_body, endStream: true);
        throw StateError('Failed after ending.');
      });
      expect(await get('/raw'), ('200', _body.length, null));
    });

    test('finishes sending, once the handler closed it through '
        'stream', () async {
      app.get('/stream', (req, res) {
        var r = res as Http2ResponseContext;
        r.detach();
        r.stream
          ..sendHeaders([Header.ascii(':status', '200')])
          ..sendData(_body);
        unawaited(r.stream.outgoingMessages.close());
        throw StateError('Failed after closing.');
      });
      expect(await get('/stream'), ('200', _body.length, null));
    });

    test('finishes sending, once the handler ended it through the stream '
        'it took before detaching', () async {
      app.get('/before', (req, res) {
        var stream = (res as Http2ResponseContext).rawResponse;
        res.detach();
        stream
          ..sendHeaders([Header.ascii(':status', '200')])
          ..sendData(_body, endStream: true);
        throw StateError('Failed after ending.');
      });
      expect(await get('/before'), ('200', _body.length, null));
    });

    for (var (name, streamOf)
        in <(String, ServerTransportStream Function(Http2RequestContext))>[
          ('stream', (req) => req.stream!),
          ('rawRequest', (req) => req.rawRequest!),
        ]) {
      test('finishes sending, once the handler closed it through the $name of '
          'its request', () async {
        app.get('/request', (req, res) {
          detach(res);
          var stream = streamOf(req as Http2RequestContext)
            ..sendHeaders([Header.ascii(':status', '200')])
            ..sendData(_body);
          unawaited(stream.outgoingMessages.close());
          throw StateError('Failed after closing.');
        });
        expect(await get('/request'), ('200', _body.length, null));
      });
    }

    test('finishes sending, once the handler ended it through a response '
        'context of its own, of the stream of the request', () async {
      app.get('/own', (req, res) {
        detach(res);
        var own = Http2ResponseContext(
          app,
          (req as Http2RequestContext).stream!,
          req,
        );
        own
          ..add(_body)
          ..close();
        throw StateError('Failed after closing.');
      });
      expect(await get('/own'), ('200', _body.length, null));
    });

    for (var (name, end)
        in <(String, void Function(StreamSink<StreamMessage>))>[
          ('close it', (sink) => sink.close()),
          (
            'add the end of it',
            (sink) => sink.add(DataStreamMessage(const [], endStream: true)),
          ),
        ]) {
      test('is reset, if it failed to $name, as a stream is being '
          'added', () async {
        var adding = StreamController<StreamMessage>();
        addTearDown(adding.close);
        app.get('/busy', (req, res) {
          var stream = detach(res)
            ..sendHeaders([Header.ascii(':status', '200')]);
          stream.outgoingMessages.addStream(adding.stream).ignore();
          end(stream.outgoingMessages);
        });
        var (_, _, error) = await get('/busy');
        expect(error, isA<StreamTransportException>());
      });
    }

    test('is reset, if the handler did not end it', () async {
      app.get('/open', (req, res) {
        detach(res)
          ..sendHeaders([Header.ascii(':status', '200')])
          ..sendData(_body);
        throw StateError('Failed before ending.');
      });
      var (status, length, error) = await get('/open');
      expect(status, '200');
      expect(length, lessThan(_body.length));
      expect(error, isA<StreamTransportException>());
    });
  });

  test('the stream of a request is that of its response', () async {
    bool? shared;
    app.get('/shared', (req, res) {
      var request = req as Http2RequestContext;
      var response = res as Http2ResponseContext;
      shared =
          identical(request.stream, response.stream) &&
          identical(request.rawRequest, response.stream);
    });
    await get('/shared');
    expect(shared, isTrue);
  });

  test('a response context of the stream of another shares it, and notes the '
      'headers it sends, and its end, of the stream the driver made', () {
    var made = _FakeStream();
    var stream = Http2ResponseContext(app, made, null).stream;
    var other = Http2ResponseContext(app, stream, null);
    expect(other.stream, same(stream));
    expect(Http2ResponseContext.sentHeaders(made), isFalse);
    other.add([120]);
    expect(Http2ResponseContext.sentHeaders(made), isTrue);
    expect(Http2ResponseContext.endedByHandler(made), isFalse);
    other.stream.outgoingMessages.close();
    expect(Http2ResponseContext.endedByHandler(made), isTrue);
  });

  test('a buffered response that its handler detached runs no finalizers, and '
      'is left to the handler', () async {
    var finalized = 0;
    app.responseFinalizers.add((req, res) {
      finalized++;
      throw StateError('A finalizer failed.');
    });
    late RequestContext request;
    late ResponseContext response;
    var closed = false;
    app.get('/buffered', (req, res) {
      request = req;
      response = res;
      req.session!['user'] = 'a';
      req.shutdownHooks.add(() => closed = true);
      res.useBuffer();
      var stream = detach(res)..sendHeaders([Header.ascii(':status', '200')]);
      // Once the handler has returned, and the driver is done with it.
      Timer(
        const Duration(milliseconds: 50),
        () => stream.sendData(_body, endStream: true),
      );
      return false;
    });
    expect(await get('/buffered'), ('200', _body.length, null));
    expect(finalized, 0);
    expect(response.cookies, isEmpty);
    expect(closed, isFalse);
    await request.close();
    expect(closed, isTrue);
  });

  test('detach gives the response\'s stream', () async {
    late ServerTransportStream first, second;
    late ServerTransportStream raw;
    app.get('/same', (req, res) {
      raw = (res as Http2ResponseContext).rawResponse;
      first = res.detach();
      second = res.detach();
      first.sendHeaders([Header.ascii(':status', '204')], endStream: true);
      return false;
    });
    expect((await get('/same')).$1, '204');
    expect(second, same(first));
    expect(first, same(raw));
  });
}
