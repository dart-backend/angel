import 'dart:io';

/// The connection of a mock request or response, with the addresses and ports it
/// is given.
class MockHttpConnectionInfo implements HttpConnectionInfo {
  @override
  final InternetAddress remoteAddress;
  @override
  final int localPort, remotePort;

  /// Describes a connection from [remoteAddress].
  MockHttpConnectionInfo({
    required this.remoteAddress,
    this.localPort = 8080,
    this.remotePort = 80,
  });
}
