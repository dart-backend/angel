/// WebSocket plugin for Angel.
library;

/// A notification from the server that something has occurred.
class WebSocketEvent<Data> {
  /// The name of the event, such as `todos::created`.
  String? eventName;

  /// What the event is about, such as the record that was created.
  Data? data;

  /// Creates an event.
  WebSocketEvent({this.eventName, this.data});

  /// Reads an event of [toJson].
  factory WebSocketEvent.fromJson(Map data) => WebSocketEvent(
    eventName: data['eventName']?.toString(),
    data: data['data'] as Data?,
  );

  /// This event, with data of type [T]. It throws if the data is not a [T].
  WebSocketEvent<T> cast<T>() {
    if (T == Data) {
      return this as WebSocketEvent<T>;
    } else {
      return WebSocketEvent<T>(eventName: eventName, data: data as T?);
    }
  }

  /// This event as JSON, as it is sent.
  Map<String, dynamic> toJson() {
    return {'eventName': eventName, 'data': data};
  }
}

/// A command sent to the server, usually corresponding to a service method.
class WebSocketAction {
  /// The id of the record that the action is about, if any.
  String? id;

  /// The name of the action, such as `todos::create`.
  String? eventName;

  /// The data sent with the action.
  dynamic data;

  /// The parameters sent with the action.
  Map<String, dynamic> params;

  /// Creates an action.
  WebSocketAction({this.id, this.eventName, this.data, this.params = const {}});

  /// A missing `id` or `eventName` is `null`, and `params` that are not a
  /// map are none.
  factory WebSocketAction.fromJson(Map data) => WebSocketAction(
    id: data['id']?.toString(),
    eventName: data['eventName']?.toString(),
    data: data['data'],
    params: switch (data['params']) {
      Map params => {
        for (var MapEntry(:key, :value) in params.entries) '$key': value,
      },
      _ => {},
    },
  );

  /// This action as JSON, as it is sent.
  Map<String, dynamic> toJson() {
    return {'id': id, 'eventName': eventName, 'data': data, 'params': params};
  }
}
