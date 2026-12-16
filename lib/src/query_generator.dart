/// A SQL statement together with its named parameters.
///
/// The statement uses `:name` placeholders that are substituted (and escaped)
/// by `mysql_client` when the query is executed.
class SqlQuery {
  /// The SQL statement with `:name` placeholders.
  final String sql;

  /// The values bound to the placeholders of [sql].
  final Map<String, dynamic> params;

  /// Creates a SQL statement with its named parameters.
  const SqlQuery(this.sql, [this.params = const {}]);

  @override
  String toString() => 'SqlQuery($sql, $params)';
}

/// Sort direction used by [QueryGenerator.orderBy].
enum SortOrder {
  /// Ascending order (`ASC`).
  asc,

  /// Descending order (`DESC`).
  desc,
}

/// Builds parameterized SQL statements for the table helpers.
///
/// Identifiers (table and column names) are always quoted with backticks and
/// values are always bound as parameters, so neither can break the statement.
///
/// Condition maps follow these rules:
/// - `{'name': 'John'}` produces `` `name` = :p0 ``
/// - `{'deleted_at': null}` produces `` `deleted_at` IS NULL ``
/// - `{'id': [1, 2, 3]}` produces `` `id` IN (:p0, :p1, :p2) ``
/// - `{'id': []}` produces `1 = 0` (matches nothing)
abstract final class QueryGenerator {
  /// Quotes an identifier with backticks, escaping embedded backticks.
  ///
  /// A dotted identifier such as `db.table` is quoted part by part.
  static String quote(String identifier) {
    final name = identifier.trim();
    if (name.isEmpty) {
      throw ArgumentError.value(identifier, 'identifier', 'Must not be empty');
    }
    if (name == '*') return name;
    return name
        .split('.')
        .map((part) => '`${part.replaceAll('`', '``')}`')
        .join('.');
  }

  /// Converts a Dart value into a value `mysql_client` can bind safely.
  ///
  /// [DateTime] values are formatted as `yyyy-MM-dd HH:mm:ss.SSS`, which
  /// MySQL accepts for `DATETIME` and `TIMESTAMP` columns (the `Z` suffix of a
  /// UTC [DateTime.toString] would otherwise make MySQL reject the value).
  static dynamic normalizeValue(dynamic value) {
    if (value is DateTime) return formatDateTime(value);
    if (value is Enum) return value.name;
    return value;
  }

  /// Formats [value] as a MySQL `DATETIME` literal (without quotes).
  static String formatDateTime(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    final ms = value.millisecond.toString().padLeft(3, '0');
    final year = value.year.toString().padLeft(4, '0');
    return '$year-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}:${two(value.second)}.$ms';
  }

  /// Builds a `WHERE` clause (including the keyword) for [conditions].
  ///
  /// Returns an empty string when [conditions] is empty. New parameters are
  /// added to [params]; their names continue from the existing entries.
  static String whereClause(
    Map<String, dynamic> conditions,
    Map<String, dynamic> params,
  ) {
    if (conditions.isEmpty) return '';
    final parts = <String>[];
    conditions.forEach((column, value) {
      final col = quote(column);
      if (value == null) {
        parts.add('$col IS NULL');
      } else if (value is Iterable) {
        final list = value.toList();
        if (list.isEmpty) {
          parts.add('1 = 0');
        } else {
          final names = list.map((v) => _bind(params, v)).join(', ');
          parts.add('$col IN ($names)');
        }
      } else {
        parts.add('$col = ${_bind(params, value)}');
      }
    });
    return ' WHERE ${parts.join(' AND ')}';
  }

  /// Builds an `ORDER BY` clause (including the keyword).
  ///
  /// [orderBy] maps column names to their [SortOrder]. Returns an empty string
  /// when it is null or empty.
  static String orderBy(Map<String, SortOrder>? orderBy) {
    if (orderBy == null || orderBy.isEmpty) return '';
    final parts = orderBy.entries.map(
      (e) => '${quote(e.key)} ${e.value == SortOrder.desc ? 'DESC' : 'ASC'}',
    );
    return ' ORDER BY ${parts.join(', ')}';
  }

  /// Builds a `LIMIT`/`OFFSET` clause.
  static String limitClause(int? limit, int? offset) {
    if (limit != null && limit < 0) {
      throw ArgumentError.value(limit, 'limit', 'Must not be negative');
    }
    if (offset != null && offset < 0) {
      throw ArgumentError.value(offset, 'offset', 'Must not be negative');
    }
    if (limit == null && (offset == null || offset == 0)) return '';
    // MySQL requires a LIMIT when OFFSET is used; this is its documented
    // "no limit" value.
    final effectiveLimit = limit ?? '18446744073709551615';
    final off = (offset == null || offset == 0) ? '' : ' OFFSET $offset';
    return ' LIMIT $effectiveLimit$off';
  }

  /// Builds a `SELECT` statement.
  static SqlQuery select(
    String tableName, {
    Map<String, dynamic> where = const {},
    List<String>? columns,
    Map<String, SortOrder>? orderBy,
    int? limit,
    int? offset,
  }) {
    final params = <String, dynamic>{};
    final cols = (columns == null || columns.isEmpty)
        ? '*'
        : columns.map(quote).join(', ');
    final sql =
        'SELECT $cols FROM ${quote(tableName)}'
        '${whereClause(where, params)}'
        '${QueryGenerator.orderBy(orderBy)}'
        '${limitClause(limit, offset)}';
    return SqlQuery(sql, params);
  }

  /// Builds a `SELECT COUNT(*)` statement.
  static SqlQuery count(
    String tableName, {
    Map<String, dynamic> where = const {},
  }) {
    final params = <String, dynamic>{};
    final sql =
        'SELECT COUNT(*) AS `count` FROM ${quote(tableName)}'
        '${whereClause(where, params)}';
    return SqlQuery(sql, params);
  }

  /// Builds an `INSERT` statement for one or more rows.
  ///
  /// All rows must have the same set of columns. When [upsertColumns] is
  /// given, an `ON DUPLICATE KEY UPDATE` clause updates those columns.
  static SqlQuery insert(
    String tableName,
    List<Map<String, dynamic>> rows, {
    List<String>? upsertColumns,
  }) {
    if (rows.isEmpty) {
      throw ArgumentError.value(rows, 'rows', 'Must not be empty');
    }
    final columns = rows.first.keys.toList();
    if (columns.isEmpty) {
      throw ArgumentError.value(rows, 'rows', 'Rows must have columns');
    }
    final params = <String, dynamic>{};
    final values = <String>[];
    for (final row in rows) {
      if (row.length != columns.length || !columns.every(row.containsKey)) {
        throw ArgumentError.value(
          row,
          'rows',
          'All rows must have the same columns as the first',
        );
      }
      final names = columns.map((c) => _bind(params, row[c])).join(', ');
      values.add('($names)');
    }
    final buffer = StringBuffer('INSERT INTO ${quote(tableName)} ')
      ..write('(${columns.map(quote).join(', ')}) ')
      ..write('VALUES ${values.join(', ')}');
    if (upsertColumns != null && upsertColumns.isNotEmpty) {
      final updates = upsertColumns
          .map(quote)
          .map((c) => '$c = VALUES($c)')
          .join(', ');
      buffer.write(' ON DUPLICATE KEY UPDATE $updates');
    }
    return SqlQuery(buffer.toString(), params);
  }

  /// Builds an `UPDATE` statement setting [values] on rows matching [where].
  static SqlQuery update(
    String tableName,
    Map<String, dynamic> values, {
    required Map<String, dynamic> where,
  }) {
    if (values.isEmpty) {
      throw ArgumentError.value(values, 'values', 'Nothing to update');
    }
    final params = <String, dynamic>{};
    final set = values.entries
        .map((e) => '${quote(e.key)} = ${_bind(params, e.value)}')
        .join(', ');
    final sql =
        'UPDATE ${quote(tableName)} SET $set'
        '${whereClause(where, params)}';
    return SqlQuery(sql, params);
  }

  /// Builds a `DELETE` statement for rows matching [where].
  static SqlQuery delete(
    String tableName, {
    required Map<String, dynamic> where,
  }) {
    final params = <String, dynamic>{};
    final sql =
        'DELETE FROM ${quote(tableName)}'
        '${whereClause(where, params)}';
    return SqlQuery(sql, params);
  }

  /// Builds a `CREATE TABLE IF NOT EXISTS` statement from a column schema.
  ///
  /// [schema] maps column names to their SQL definitions. [constraints] are
  /// appended verbatim (for example `UNIQUE KEY uq_email (email)` or
  /// `FOREIGN KEY (role_id) REFERENCES roles(id)`).
  static String createTable(
    String tableName,
    Map<String, String> schema, {
    List<String> constraints = const [],
    String? tableOptions,
  }) {
    if (schema.isEmpty) {
      throw ArgumentError.value(schema, 'schema', 'Must define columns');
    }
    final defs = [
      ...schema.entries.map((e) => '${quote(e.key)} ${e.value.trim()}'),
      ...constraints.map((c) => c.trim()).where((c) => c.isNotEmpty),
    ];
    final options = (tableOptions == null || tableOptions.trim().isEmpty)
        ? ''
        : ' ${tableOptions.trim()}';
    return 'CREATE TABLE IF NOT EXISTS ${quote(tableName)} '
        '(${defs.join(', ')})$options';
  }

  static String _bind(Map<String, dynamic> params, dynamic value) {
    final name = 'p${params.length}';
    params[name] = normalizeValue(value);
    return ':$name';
  }
}
