import 'package:angel3_framework/angel3_framework.dart';
import 'package:test/test.dart';

void main() {
  test('a handler tagged with a requirement has it', () {
    const requirement = SecurityRequirement([
      SecurityScheme.bearer,
    ], status: 403);
    RequestHandler handler = requirement.tag(
      (RequestContext req, ResponseContext res) => true,
    );
    expect(SecurityRequirement.of(handler), [same(requirement)]);
    expect(
      SecurityRequirement.of((RequestContext req, ResponseContext res) => true),
      isEmpty,
    );
    expect(requirement.status, 403);
    expect(SecurityScheme.bearer.definition['scheme'], 'bearer');
  });

  test('chain has the requirements of its handlers', () {
    const bearer = SecurityRequirement([SecurityScheme.bearer]);
    const basic = SecurityRequirement([SecurityScheme.basic]);
    RequestHandler a = bearer.tag((req, res) => true);
    RequestHandler b = basic.tag((req, res) => true);
    expect(SecurityRequirement.of(chain([a, (req, res) => true, b])), [
      same(bearer),
      same(basic),
    ]);
    expect(SecurityRequirement.of(chain([(req, res) => true])), isEmpty);
  });

  test('a requirement requires no roles unless given', () {
    const plain = SecurityRequirement([SecurityScheme.bearer]);
    expect(plain.roles, [isEmpty]);
    expect(plain.forbiddenStatus, isNull);
    expect(plain.description, isNull);

    const admin = SecurityRequirement(
      [SecurityScheme.bearer],
      roles: [
        ['analyst'],
        ['admin'],
      ],
      forbiddenStatus: 403,
      description: 'during office hours',
    );
    expect(admin.roles, [
      ['analyst'],
      ['admin'],
    ]);
    expect(admin.forbiddenStatus, 403);
    expect(admin.description, 'during office hours');
  });

  test('a requirement that checks roles or a description responds 403 to '
      'a user who fails it, unless given another status', () {
    const bearer = [SecurityScheme.bearer];
    expect(
      const SecurityRequirement(
        bearer,
        roles: [
          ['admin'],
        ],
      ).forbiddenStatus,
      403,
    );
    expect(
      const SecurityRequirement(
        bearer,
        roles: [
          ['analyst'],
          ['admin', 'auditor'],
        ],
      ).forbiddenStatus,
      403,
    );
    expect(
      const SecurityRequirement(
        bearer,
        description: 'on weekdays',
      ).forbiddenStatus,
      403,
    );
    expect(
      const SecurityRequirement(
        bearer,
        roles: [
          ['admin'],
        ],
        forbiddenStatus: 404,
      ).forbiddenStatus,
      404,
    );
  });

  test('a requirement of no roles, or of an alternative of none, and no '
      'description, has no forbidden status', () {
    const bearer = [SecurityScheme.bearer];
    expect(const SecurityRequirement(bearer).forbiddenStatus, isNull);
    expect(
      const SecurityRequirement(bearer, roles: []).forbiddenStatus,
      isNull,
    );
    expect(
      const SecurityRequirement(
        bearer,
        roles: [
          ['admin'],
          [],
        ],
      ).forbiddenStatus,
      isNull,
    );
  });
}
