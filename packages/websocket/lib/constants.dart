/// The action that signs a socket in with a JWT.
const String authenticateAction = 'authenticate';

/// The action that calls `index`.
const String indexAction = 'index';

/// The action that calls `read`.
const String readAction = 'read';

/// The action that calls `create`.
const String createAction = 'create';

/// The action that calls `modify`.
const String modifyAction = 'modify';

/// The action that calls `update`.
const String updateAction = 'update';

/// The action that calls `remove`.
const String removeAction = 'remove';

/// The event that tells a client that it is signed in.
const String authenticatedEvent = 'authenticated';

/// The event that tells a client of an error.
const String errorEvent = 'error';

/// The event of a call of `index`.
const String indexedEvent = 'indexed';

/// The event of a call of `read`.
const String readEvent = 'read';

/// The event of a call of `create`.
const String createdEvent = 'created';

/// The event of a call of `modify`.
const String modifiedEvent = 'modified';

/// The event of a call of `update`.
const String updatedEvent = 'updated';

/// The event of a call of `remove`.
const String removedEvent = 'removed';

/// The standard Angel service actions.
const List<String> actions = <String>[
  indexAction,
  readAction,
  createAction,
  modifyAction,
  updateAction,
  removeAction,
];

/// The standard Angel service events.
const List<String> events = <String>[
  indexedEvent,
  readEvent,
  createdEvent,
  modifiedEvent,
  updatedEvent,
  removedEvent,
];

/// The close code of a socket that the server closes once the JWT it is
/// signed in with expires, after which the client connects again: of the
/// codes `4000` to `4999` that applications define, as `web_socket_channel`
/// does not send `1008` (policy violation).
const int jwtExpiredCloseCode = 4001;
