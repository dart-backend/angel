import 'dart:async';
import 'dart:convert' show Converter;
import 'dart:io';
import 'dart:typed_data';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http2.dart';
import 'package:http2/transport.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

const int _mb = 1024 * 1024;

/// How a body is streamed over HTTP/2 to a client that does not read it, or
/// that leaves.
void main() {
  late Angel app;
  late AngelHttp2 driver;
  late SecureSocket socket;
  late ClientTransportConnection connection;
  late List<LogRecord> errors;

  /// Bytes that the server read of the source, and whether that was cancelled.
  late int read;
  late bool cancelled;

  /// [size] bytes, whose chunks are noted.
  Stream<List<int>> source(int size) {
    var chunk = Uint8List(64 * 1024);
    for (var i = 0; i < chunk.length; i++) {
      chunk[i] = (i * 7919) >> 5 & 0xff;
    }
    Stream<List<int>> generate() async* {
      try {
        for (var sent = 0; sent < size; sent += chunk.length) {
          read += chunk.length;
          yield chunk;
        }
      } finally {
        cancelled = read < size;
      }
    }

    return generate();
  }

  setUp(() async {
    read = 0;
    cancelled = false;
    errors = [];
    hierarchicalLoggingEnabled = true;
    app = Angel(logger: Logger.detached('backpressure'));
    app.logger.onRecord.listen((record) {
      if (record.level >= Level.SEVERE) errors.add(record);
    });
    driver = AngelHttp2(
      app,
      SecurityContext()
        ..useCertificateChain('dev.pem')
        ..usePrivateKey('dev.key', password: 'dartdart')
        ..setAlpnProtocols(['h2'], true),
    )..closeTimeout = const Duration(seconds: 1);
    driver.stallTimeout = const Duration(milliseconds: 500);
    var server = await driver.startServer();
    socket = await SecureSocket.connect(
      '127.0.0.1',
      server.port,
      onBadCertificate: (_) => true,
      supportedProtocols: ['h2'],
    );
    connection = ClientTransportConnection.viaSocket(socket);
    addTearDown(() async {
      socket.destroy();
      await driver.close();
    });
  });

  ClientTransportStream request({Map<String, String> headers = const {}}) =>
      connection.makeRequest([
        Header.ascii(':method', 'GET'),
        Header.ascii(':path', '/'),
        Header.ascii(':scheme', 'https'),
        Header.ascii(':authority', 'localhost'),
        for (var MapEntry(:key, :value) in headers.entries)
          Header.ascii(key, value),
      ], endStream: true);

  Future<List<int>> bodyOf(ClientTransportStream stream) async {
    var body = BytesBuilder();
    await for (var message in stream.incomingMessages) {
      if (message is DataStreamMessage) body.add(message.bytes);
    }
    return body.takeBytes();
  }

  /// Waits until [done], for at most five seconds.
  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 250 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
  }

  for (var encoded in [false, true]) {
    var headers = {if (encoded) 'accept-encoding': 'x-same'};

    group(encoded ? 'an encoded body' : 'a body', () {
      setUp(() {
        // Of an encoder whose output is as long as its input.
        if (encoded) app.encoders['x-same'] = const _Same();
      });

      test('is read as fast as the client takes it', () async {
        const size = 32 * _mb;
        app.get('/', (req, res) => source(size).pipe(res));
        var messages = StreamIterator(
          request(headers: headers).incomingMessages,
        );
        expect(await messages.moveNext(), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(read, inExclusiveRange(0, 4 * _mb));
        var length = 0;
        while (await messages.moveNext()) {
          if (messages.current case DataStreamMessage(:var bytes)) {
            length += bytes.length;
          }
        }
        expect(length, size);
        expect(read, size);
        expect(errors, isEmpty);
      });

      for (var reset in [true, false]) {
        test('ends once the client '
            '${reset ? 'resets the stream' : 'disconnects'}', () async {
          var done = Completer<void>();
          app.get('/', (req, res) async {
            await res.addStream(source(32 * _mb));
            // Dropped, with no error.
            res.write('late');
            done.complete();
          });
          var stream = request(headers: headers);
          var messages = StreamIterator(stream.incomingMessages);
          expect(await messages.moveNext(), isTrue);
          await until(() => read > 0);
          reset ? stream.terminate() : socket.destroy();
          await done.future.timeout(const Duration(seconds: 5));
          await until(() => cancelled);
          expect(read, lessThan(4 * _mb));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          expect(errors, isEmpty);
        });
      }
    });
  }

  test('writes and streams after one another arrive in order', () async {
    app.get('/', (req, res) async {
      res.write('a');
      await res.addStream(Stream.value('b'.codeUnits));
      res.write('c');
      await res.addStream(Stream.value('d'.codeUnits));
      await res.addStream(const Stream.empty());
      res.write('e');
    });
    expect(String.fromCharCodes(await bodyOf(request())), 'abcde');
    expect(errors, isEmpty);
  });

  test('what is written during a stream is sent between its chunks', () async {
    app.get('/', (req, res) async {
      var events = StreamController<List<int>>();
      var adding = res.addStream(events.stream);
      events.add('1'.codeUnits);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      res.write('2');
      events.add('3'.codeUnits);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await events.close();
      res.write('4');
      await adding;
      res.write('5');
    });
    expect(String.fromCharCodes(await bodyOf(request())), '12345');
    expect(errors, isEmpty);
  });

  test('two streams at once are both sent whole', () async {
    app.get('/', (req, res) async {
      await Future.wait([
        res.addStream(source(_mb)),
        res.addStream(source(_mb)),
      ]);
      await res.addStream(source(_mb));
    });
    expect(await bodyOf(request()), hasLength(3 * _mb));
    expect(errors, isEmpty);
  });

  test('a stream added as another ends is sent whole', () async {
    app.get('/', (req, res) async {
      var first = res.addStream(source(_mb));
      Future<void>? second;
      // While the first one's last chunks still wait for the client.
      while (read < _mb) {
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      second = res.addStream(source(_mb));
      res.write('x');
      await Future.wait([first, second]);
    });
    var stream = request();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await bodyOf(stream), hasLength(2 * _mb + 1));
    expect(errors, isEmpty);
  });

  test(
    'a stream added as another ends is dropped if the client leaves',
    () async {
      var added = Completer<void>(), done = Completer<void>();
      var second = StreamController<List<int>>();
      app.get('/', (req, res) async {
        // One chunk, more than the client takes.
        var first = res.addStream(Stream.value(Uint8List(_mb)));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        var next = res.addStream(second.stream);
        added.complete();
        await Future.wait([first, next]);
        done.complete();
      });
      var stream = request();
      var messages = StreamIterator(stream.incomingMessages);
      expect(await messages.moveNext(), isTrue);
      await added.future;
      stream.terminate();
      // Without timers running, as in an endless loop, this would not time out.
      await done.future.timeout(const Duration(seconds: 5));
      expect(second.hasListener, isFalse);
      expect(errors, isEmpty);
    },
  );

  test('a stream that the handler does not wait for is cut off', () async {
    var events = StreamController<List<int>>()..add('1'.codeUnits);
    app.get('/', (req, res) async {
      unawaited(res.addStream(events.stream));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    expect(String.fromCharCodes(await bodyOf(request())), '1');
    expect(events.hasListener, isFalse);
    expect(errors, isEmpty);
  });

  for (var size in [_mb, 65535 + 1000]) {
    test('a client that takes nothing of a response of $size bytes that ended '
        'is cut off', () async {
      var closed = Completer<void>();
      app.get('/', (req, res) async {
        req.shutdownHooks.add(closed.complete);
        unawaited(res.addStream(Stream.value(Uint8List(size))));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      var messages = StreamIterator(request().incomingMessages);
      expect(await messages.moveNext(), isTrue);
      await closed.future.timeout(const Duration(seconds: 5));
      await expectLater(() async {
        while (await messages.moveNext()) {}
      }(), throwsA(isA<StreamTransportException>()));
      expect(errors, isEmpty);
    });
  }

  var ways = <String, FutureOr<void> Function(ResponseContext)>{
    'a large write': (res) => res.add(Uint8List(_mb)),
    'small writes': (res) {
      for (var i = 0; i < 256; i++) {
        res.add(Uint8List(4096));
      }
    },
    'a value': (res) => res.json('a' * (_mb - 2)),
    'a buffer': (res) {
      res.useBuffer();
      res.add(Uint8List(_mb));
    },
    'an awaited stream': (res) => res.addStream(Stream.value(Uint8List(_mb))),
    'an awaited endless stream': (res) => res.addStream(source(1 << 40)),
  };
  for (var MapEntry(key: way, value: respond) in ways.entries) {
    test('a client that takes nothing of $way is cut off', () async {
      var closed = Completer<void>();
      app.get('/', (req, res) async {
        req.shutdownHooks.add(closed.complete);
        await respond(res);
      });
      var messages = StreamIterator(request().incomingMessages);
      expect(await messages.moveNext(), isTrue);
      await closed.future.timeout(const Duration(seconds: 5));
      await expectLater(() async {
        while (await messages.moveNext()) {}
      }(), throwsA(isA<StreamTransportException>()));
      expect(errors, isEmpty);
    });

    if (way.contains('endless')) continue;
    test('a client that is slow to take $way is not', () async {
      // Its many messages take the client over 2.5 seconds, and a busy machine
      // can make it wait over half a second for the next ones. Still less than
      // the whole takes, as the limit is not for that.
      if (way == 'small writes') driver.stallTimeout = Duration(seconds: 2);
      app.get('/', (req, res) async => await respond(res));
      var length = 0;
      await for (var message in request().incomingMessages) {
        if (message is DataStreamMessage) length += message.bytes.length;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(length, _mb);
      expect(errors, isEmpty);
    });
  }

  for (var size in [1000, 100000, _mb]) {
    var rawWays = <String, Future<void> Function(Http2ResponseContext)>{
      'trailers': (res) async => res.stream.sendHeaders([
        Header.ascii('x-end', 'raw'),
      ], endStream: true),
      'data': (res) async => res.stream.sendData('raw'.codeUnits),
      'data, and more of the response': (res) async {
        res.stream.sendData('ra'.codeUnits);
        res.write('w');
      },
      'the last data': (res) async =>
          res.stream.sendData('raw'.codeUnits, endStream: true),
      'a stream': (res) => res.stream.outgoingMessages.addStream(
        Stream.value(DataStreamMessage('raw'.codeUnits)),
      ),
      'data, detached': (res) async {
        var stream = res.detach()..sendData('raw'.codeUnits);
        await stream.outgoingMessages.close();
      },
      'trailers, detached': (res) async => res.detach().sendHeaders([
        Header.ascii('x-end', 'raw'),
      ], endStream: true),
    };
    for (var MapEntry(key: way, value: send) in rawWays.entries) {
      test('a handler can send $way itself after $size bytes', () async {
        app.get('/', (req, res) async {
          res.add(Uint8List(size));
          await send(res as Http2ResponseContext);
        });
        var body = BytesBuilder();
        var trailer = '';
        await for (var message in request().incomingMessages.timeout(
          const Duration(seconds: 5),
        )) {
          switch (message) {
            case DataStreamMessage(:var bytes):
              body.add(bytes);
            case HeadersStreamMessage(:var headers) when body.isNotEmpty:
              trailer = String.fromCharCodes(headers.single.value);
          }
        }
        var bytes = body.takeBytes();
        expect(String.fromCharCodes(bytes.skip(size)) + trailer, 'raw');
        expect(errors, isEmpty);
      });
    }
  }

  test('a client may take nothing for ever without a stallTimeout', () async {
    driver.stallTimeout = null;
    app.get('/', (req, res) => res.addStream(source(_mb)));
    var messages = StreamIterator(request().incomingMessages);
    expect(await messages.moveNext(), isTrue);
    await Future<void>.delayed(const Duration(seconds: 1));
    var length = 0;
    while (await messages.moveNext()) {
      if (messages.current case DataStreamMessage(:var bytes)) {
        length += bytes.length;
      }
    }
    expect(length, _mb);
  });

  test('a stream that has nothing to send for long is not cut off', () async {
    app.get('/', (req, res) async {
      Stream<List<int>> events() async* {
        yield '1'.codeUnits;
        await Future<void>.delayed(const Duration(seconds: 1));
        yield '2'.codeUnits;
      }

      await res.addStream(events());
    });
    expect(String.fromCharCodes(await bodyOf(request())), '12');
    expect(errors, isEmpty);
  });

  test('a client that is slow to take a response that ended is not', () async {
    app.get('/', (req, res) async {
      unawaited(res.addStream(Stream.value(Uint8List(_mb))));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    var length = 0;
    var elapsed = Stopwatch()..start();
    await for (var message in request().incomingMessages) {
      if (message is DataStreamMessage) length += message.bytes.length;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(length, _mb);
    expect(elapsed.elapsed, greaterThan(const Duration(seconds: 1)));
    expect(errors, isEmpty);
  });

  test('a stream that fails while the client waits aborts at once', () async {
    app.get('/', (req, res) async {
      Stream<List<int>> failing() async* {
        yield Uint8List(_mb);
        throw StateError('broken source');
      }

      await res.addStream(failing());
    });
    var stream = request();
    var messages = StreamIterator(stream.incomingMessages);
    expect(await messages.moveNext(), isTrue);
    await expectLater(() async {
      while (await messages.moveNext()) {}
    }(), throwsA(isA<StreamTransportException>()));
    expect(errors.first.error.toString(), contains('broken source'));
  });
}

/// Encodes bytes as they are.
class _Same extends Converter<List<int>, List<int>> {
  const _Same();

  @override
  List<int> convert(List<int> input) => input;

  @override
  Sink<List<int>> startChunkedConversion(Sink<List<int>> sink) => sink;
}
