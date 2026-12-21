const String authenticateAction = 'authenticate';
const String indexAction = 'index';
const String readAction = 'read';
const String createAction = 'create';
const String modifyAction = 'modify';
const String updateAction = 'update';
const String removeAction = 'remove';

const String authenticatedEvent = 'authenticated';
const String errorEvent = 'error';
const String indexedEvent = 'indexed';
const String readEvent = 'read';
const String createdEvent = 'created';
const String modifiedEvent = 'modified';
const String updatedEvent = 'updated';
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
