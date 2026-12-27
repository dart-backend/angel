/// Some of the reserved words of SQL.
const List<String> sqlReservedWords = [
  'SELECT',
  'UPDATE',
  'INSERT',
  'DELETE',
  'FROM',
  'ASC',
  'DESC',
  'VALUES',
  'RETURNING',
  'ORDER',
  'BY',
];

/// Applies additional attributes to a database column.
class Column {
  /// The [length] of a column that does not give one.
  static const int defaultLength = 255;

  /// The [precision] of a column that does not give one, on databases such as
  /// MySQL and MariaDB that have no `NUMERIC` without one.
  static const int defaultPrecision = 17;

  /// The [scale] of a column that gives a precision but no scale, or the
  /// precision if smaller, and of a column that gives neither on databases
  /// such as MySQL and MariaDB that have no `NUMERIC` without them.
  static const int defaultScale = 3;

  /// If `true`, a SQL field will be nullable.
  final bool isNullable;

  /// Specifies this column name.
  final String? name;

  /// Specifies the length of a `VARCHAR`.
  final int length;

  /// Specifies the precision of a `NUMERIC` or `DECIMAL`, or `null` for none,
  /// which PostgreSQL takes for an unbounded `NUMERIC`, and MySQL and MariaDB
  /// for [defaultPrecision].
  final int? precision;

  /// Specifies the scale of a `NUMERIC` or `DECIMAL`, or `null` for none.
  /// With a [precision], none is [defaultScale], or the precision if smaller,
  /// not the 0 of SQL's `NUMERIC(precision)`, which would round values to
  /// whole numbers; give 0 for that. Without a precision, none is
  /// [defaultScale] where [defaultPrecision] is used, and a scale has the
  /// precision [defaultPrecision].
  final int? scale;

  /// Specifies the timezone for temporal field.
  final String? timezone;

  /// Explicitly defines a SQL type for this column.
  final ColumnType type;

  /// Specifies what kind of index this column is, if any.
  final IndexType indexType;

  /// A custom SQL expression to execute, instead of a named column.
  final String? expression;

  /// Specifies the default value: a [String] is a string literal, which the
  /// migration runner quotes and escapes, and `RawSql` is SQL, such as
  /// `RawSql('CURRENT_TIMESTAMP')`.
  final dynamic defaultValue;

  /// Creates a column that is a nullable `varchar` without an index, unless
  /// given otherwise.
  const Column({
    this.isNullable = true,
    this.length = defaultLength,
    this.precision,
    this.scale,
    this.name,
    this.timezone,
    this.type = ColumnType.varChar,
    this.indexType = IndexType.none,
    this.expression,
    this.defaultValue,
  });

  /// Returns `true` if [expression] is not `null`.
  bool get hasExpression => expression != null;
}

/// A [Column] that is the primary key of its table.
class PrimaryKey extends Column {
  /// Creates a primary key of [columnType], which the database numbers itself by
  /// default.
  const PrimaryKey({ColumnType columnType = ColumnType.serial})
    : super(type: columnType, indexType: IndexType.primaryKey);
}

/// Marks a field as the primary key, numbered by the database.
const Column primaryKey = PrimaryKey();

/// Maps to SQL index types.
enum IndexType {
  /// No index.
  none,

  /// Standard index.
  standardIndex,

  /// A primary key.
  primaryKey,

  /// A *unique* index.
  unique,
}

/// Maps to SQL data types.
///
/// Features all types from this list: http://www.tutorialspoint.com/sql/sql-data-types.htm
class ColumnType {
  /// The name of this data type.
  final String name;

  /// Whether the type takes a length, as `varchar(255)` does.
  final bool hasLength;

  /// Whether the type takes a precision, as `numeric(10)` does.
  final bool hasPrecision;

  /// Whether the type takes a scale, as `numeric(10, 2)` does.
  final bool hasScale;

  /// Whether the type has a time zone.
  final bool hasTimezone;

  /// Creates the type called [name] in SQL. It is written as it is, so a type of
  /// one database only can be used too.
  const ColumnType(
    this.name, {
    this.hasLength = false,
    this.hasPrecision = false,
    this.hasScale = false,
    this.hasTimezone = false,
  });

  /// `boolean`: true or false.
  static const ColumnType boolean = ColumnType('boolean');

  /// `smallserial`: a [smallInt] that the database numbers itself.
  static const ColumnType smallSerial = ColumnType('smallserial');

  /// `serial`: an [int] that the database numbers itself.
  static const ColumnType serial = ColumnType('serial');

  /// `bigserial`: a [bigInt] that the database numbers itself.
  static const ColumnType bigSerial = ColumnType('bigserial');

  // Numbers
  /// `bigint`: an integer of 64 bits.
  static const ColumnType bigInt = ColumnType('bigint');

  /// `int`: an integer of 32 bits.
  static const ColumnType int = ColumnType('int');

  /// `smallint`: an integer of 16 bits.
  static const ColumnType smallInt = ColumnType('smallint');

  /// `tinyint`: an integer of 8 bits. PostgreSQL has none.
  static const ColumnType tinyInt = ColumnType('tinyint');

  /// `bit`: a single bit.
  static const ColumnType bit = ColumnType('bit');

  /// `decimal`: an exact number, with a precision and a scale.
  static const ColumnType decimal = ColumnType(
    'decimal',
    hasPrecision: true,
    hasScale: true,
  );

  /// `numeric`: an exact number, with a precision and a scale.
  static const ColumnType numeric = ColumnType(
    'numeric',
    hasPrecision: true,
    hasScale: true,
  );

  /// `money`: an amount of money, of PostgreSQL and SQL Server.
  static const ColumnType money = ColumnType('money');

  /// `smallmoney`: a smaller [money], of SQL Server.
  static const ColumnType smallMoney = ColumnType('smallmoney');

  /// `float`: an approximate number, whose size depends on the database.
  static const ColumnType float = ColumnType('float');

  /// `real`: an approximate number, whose size depends on the database.
  static const ColumnType real = ColumnType('real');

  /// `double precision`: an approximate number of 64 bits.
  static const ColumnType double = ColumnType('double precision');

  // Dates and times
  /// `datetime`: a date and time. PostgreSQL has none: there, its
  /// migrations declare a [timeStamp].
  static const ColumnType dateTime = ColumnType('datetime');

  /// `smalldatetime`: a date and time to the minute, of SQL Server.
  static const ColumnType smallDateTime = ColumnType('smalldatetime');

  /// `date`: a date without a time.
  static const ColumnType date = ColumnType('date');

  /// `time`: a time without a date.
  static const ColumnType time = ColumnType('time');

  /// `timestamp`: a date and time without a time zone.
  static const ColumnType timeStamp = ColumnType('timestamp');

  /// A date and time with a time zone.
  static const ColumnType timeStampWithTimeZone = ColumnType(
    'timestamptz',
    hasTimezone: true,
  );

  // Strings
  /// `char`: text of a fixed length.
  static const ColumnType char = ColumnType('char', hasLength: true);

  /// `varchar`: text of at most a given length.
  static const ColumnType varChar = ColumnType('varchar', hasLength: true);

  /// `varchar(max)`: long text, of SQL Server.
  static const ColumnType varCharMax = ColumnType('varchar(max)');

  /// `text`: text of any length, up to the limit of the database.
  static const ColumnType text = ColumnType('text');

  // Unicode strings
  /// `nchar`: Unicode text of a fixed length.
  static const ColumnType nChar = ColumnType('nchar', hasLength: true);

  /// `nvarchar`: Unicode text of at most a given length.
  static const ColumnType nVarChar = ColumnType('nvarchar', hasLength: true);

  /// `nvarchar(max)`: long Unicode text, of SQL Server.
  static const ColumnType nVarCharMax = ColumnType('nvarchar(max)');

  /// `ntext`: long Unicode text, of SQL Server.
  static const ColumnType nText = ColumnType('ntext', hasLength: true);

  // Binary
  /// `binary`: bytes of a fixed length.
  static const ColumnType binary = ColumnType('binary');

  /// `varbinary`: bytes of a variable length.
  static const ColumnType varBinary = ColumnType('varbinary');

  /// `varbinary(max)`: many bytes, of SQL Server.
  static const ColumnType varBinaryMax = ColumnType('varbinary(max)');

  /// `image`: many bytes, of SQL Server.
  static const ColumnType image = ColumnType('image');

  // JSON.
  /// `json`: JSON, which PostgreSQL keeps as text.
  static const ColumnType json = ColumnType('json');

  /// `jsonb`: PostgreSQL's binary JSON, which can be indexed.
  static const ColumnType jsonb = ColumnType('jsonb');

  // UUID.

  /// A UUID, of a `String` such as `6f1c2a8e-3b4d-4e5f-8a9b-0c1d2e3f4a5b`:
  /// `uuid` on PostgreSQL, `CHAR(36)` of a binary collation on MySQL and
  /// MariaDB, and `TEXT` on SQLite.
  static const ColumnType uuid = ColumnType('uuid');

  // Misc.
  /// `sql_variant`: a value of almost any type, of SQL Server.
  static const ColumnType sqlVariant = ColumnType('sql_variant');

  /// `uniqueidentifier`: a UUID, of SQL Server.
  static const ColumnType uniqueIdentifier = ColumnType('uniqueidentifier');

  /// `xml`: an XML document.
  static const ColumnType xml = ColumnType('xml');

  /// `cursor`: a reference to a cursor, of SQL Server.
  static const ColumnType cursor = ColumnType('cursor');

  /// `table`: a set of rows, of SQL Server.
  static const ColumnType table = ColumnType('table');
}
