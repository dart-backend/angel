import 'dart:async';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http2.dart';
import 'package:http2/transport.dart';
import 'package:test/test.dart';

/// A stream that takes what is sent on it, as the driver's would.
class _FakeStream extends ServerTransportStream {
  final sent = StreamController<StreamMessage>();
  @override
  int get id => 1;
  @override
  Stream<StreamMessage> get incomingMessages => const Stream.empty();
  @override
  StreamSink<StreamMessage> get outgoingMessages => sent.sink;
  @override
  set onTerminated(void Function(int?) value) {}
  @override
  void terminate() {}
  @override
  bool get canPush => false;
  @override
  ServerTransportStream push(List<Header> requestHeaders) =>
      throw UnsupportedError('push');
}

void main() {
  // The driver looks the stream up as it made it, not as the response wraps
  // it.
  test('a response notes its headers and end on the stream it was made '
      'with', () async {
    var raw = _FakeStream()..sent.stream.listen((_) {});
    var res = Http2ResponseContext(Angel(), raw, null);
    expect(res.stream, isNot(same(raw)));
    expect(Http2ResponseContext.sentHeaders(raw), isFalse);
    res.add([1]);
    expect(Http2ResponseContext.sentHeaders(raw), isTrue);
    expect(Http2ResponseContext.endedByHandler(raw), isFalse);
    await res.close();
    expect(Http2ResponseContext.endedByHandler(raw), isTrue);
  });
}
