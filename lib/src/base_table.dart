import 'dart:async';

import 'package:mysql_client/mysql_client.dart';

import 'base_table_model.dart';
import 'query_generator.dart';
import 'tarsier_mysql_storage_base.dart';

/// Abstract class for defining a base table for database operations.
///
/// This class provides common CRUD (Create, Read, Update, Delete)
/// operations and a framework for creating dynamic tables in the database.
///
/// To use this class:
/// - Extend it and define a concrete implementation for your table.
/// - Implement the `fromMap` and `toMap` functions for converting objects to/from the database format.
///
/// Condition maps (`where`, `get`, `count`, ...) match columns by equality.
/// A `null` value matches `IS NULL` and a [List] value matches `IN (...)`:
/// ```dart
/// await userTable.where({'role_id': [1, 2], 'deleted_at': null});
/// ```
///
/// Example:
/// ```dart
/// class UserTable extends BaseTable<User> {
///   UserTable()
///       : super(
///           tableName: User.tableName,
///           schema: User.schema,
///           fromMap: (map) => User.fromMap(map),
///           toMap: (user) => user.toMap(),
///         );
/// }
/// ```
abstract class BaseTable<T extends BaseTableModel> {
  /// The name of the table in the database.
  final String tableName;

  /// The schema of the table, where the key is the column name, and the value is its SQL type definition.
  final Map<String, String> schema;

  /// Function to convert a map from the database into a model object.
  final T Function(Map<String, dynamic>) fromMap;

  /// Function to convert a model object into a map for the database.
  final Map<String, dynamic> Function(T) toMap;

  /// The primary key column used by [find], [update] and [delete].
  /// Defaults to `id`.
  final String primaryKey;

  /// Table-level constraints appended to the `CREATE TABLE` statement, such
  /// as `UNIQUE KEY uq_email (email)` or
  /// `FOREIGN KEY (role_id) REFERENCES roles(id) ON DELETE CASCADE`.
  final List<String> constraints;

  /// Table options appended after the column list, such as
  /// `ENGINE=InnoDB DEFAULT CHARSET=utf8mb4`.
  final String? tableOptions;

  /// Constructor for the `BaseTable`.
  ///
  /// - [tableName]: The name of the table in the database.
  /// - [schema]: A map defining the schema of the table.
  /// - [fromMap]: A function to map database rows to model objects.
  /// - [toMap]: A function to map model objects to database rows.
  /// - [primaryKey]: The primary key column, `id` by default.
  /// - [constraints]: Extra table constraints for `CREATE TABLE`.
  /// - [tableOptions]: Table options for `CREATE TABLE`.
  BaseTable({
    required this.tableName,
    required this.schema,
    required this.fromMap,
    required this.toMap,
    this.primaryKey = 'id',
    this.constraints = const [],
    this.tableOptions,
  });

  /// The `CREATE TABLE IF NOT EXISTS` statement for this table.
  String get createTableQuery => QueryGenerator.createTable(
    tableName,
    schema,
    constraints: constraints,
    tableOptions: tableOptions,
  );

  /// The storage used to run statements.
  TarsierMySQLStorage get storage => TarsierMySQLStorage();

  /// Creates the table in the database if it does not exist.
  ///
  /// This method dynamically generates the `CREATE TABLE` SQL
  /// based on the table schema and executes it.
  ///
  /// - [db]: Optional connection to use instead of the shared one.
  Future<void> createTable([MySQLConnection? db]) async {
    if (db != null) {
      await db.execute(createTableQuery);
    } else {
      await storage.execute(createTableQuery);
    }
  }

  /// Drops the table if it exists.
  Future<void> dropTable() async {
    await storage.execute(
      'DROP TABLE IF EXISTS ${QueryGenerator.quote(tableName)}',
    );
  }

  /// Retrieves all rows from the table.
  ///
  /// - [orderBy]: Columns to sort by, e.g. `{'created_at': SortOrder.desc}`.
  /// - [limit] / [offset]: Pagination.
  ///
  /// Returns a list of model objects.
  Future<List<T>> all({
    Map<String, SortOrder>? orderBy,
    int? limit,
    int? offset,
  }) {
    return where(const {}, orderBy: orderBy, limit: limit, offset: offset);
  }

  /// Retrieves all rows matching [conditions].
  Future<List<T>> where(
    Map<String, dynamic> conditions, {
    Map<String, SortOrder>? orderBy,
    int? limit,
    int? offset,
  }) async {
    final rows = await whereMaps(
      conditions,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
    return rows.map(fromMap).toList();
  }

  /// Like [where] but returns raw row maps, optionally only some [columns].
  Future<List<Map<String, dynamic>>> whereMaps(
    Map<String, dynamic> conditions, {
    List<String>? columns,
    Map<String, SortOrder>? orderBy,
    int? limit,
    int? offset,
  }) {
    return _query(
      QueryGenerator.select(
        tableName,
        where: conditions,
        columns: columns,
        orderBy: orderBy,
        limit: limit,
        offset: offset,
      ),
    );
  }

  /// Retrieves one page of rows. [page] starts at 1.
  Future<List<T>> paginate({
    int page = 1,
    int perPage = 20,
    Map<String, dynamic> conditions = const {},
    Map<String, SortOrder>? orderBy,
  }) {
    if (page < 1) throw ArgumentError.value(page, 'page', 'Must be >= 1');
    if (perPage < 1) {
      throw ArgumentError.value(perPage, 'perPage', 'Must be >= 1');
    }
    return where(
      conditions,
      orderBy: orderBy,
      limit: perPage,
      offset: (page - 1) * perPage,
    );
  }

  /// Retrieves a single row by a specific column value.
  ///
  /// - [whereConditions]: The where clause in Map form.
  ///
  /// Returns the matching model object or `null` if no match is found.
  Future<T?> get(
    Map<String, dynamic> whereConditions, {
    Map<String, SortOrder>? orderBy,
  }) async {
    final rows = await whereMaps(whereConditions, orderBy: orderBy, limit: 1);
    return rows.isEmpty ? null : fromMap(rows.first);
  }

  /// Retrieves the row whose [primaryKey] equals [id], or `null`.
  Future<T?> find(Object id) => get({primaryKey: id});

  /// Counts the rows matching [conditions] (all rows when empty).
  Future<int> count([Map<String, dynamic> conditions = const {}]) async {
    final query = QueryGenerator.count(tableName, where: conditions);
    final result = await storage.execute(query.sql, query.params);
    return int.parse(result.rows.first.colAt(0) ?? '0');
  }

  /// Inserts a model object into the database.
  ///
  /// - [data]: The model object to be inserted.
  ///
  /// Returns the ID of the inserted row.
  Future<BigInt> createObject(T data) => create(toMap(data));

  /// Inserts a map of data into the database.
  ///
  /// A `null` (or `0`) primary key value is left out so that
  /// `AUTO_INCREMENT` assigns it.
  ///
  /// - [data]: A map representing the row to be inserted.
  ///
  /// Returns the ID of the inserted row.
  Future<BigInt> create(Map<String, dynamic> data) async {
    final query = QueryGenerator.insert(tableName, [_withoutEmptyKey(data)]);
    final result = await storage.execute(query.sql, query.params);
    return result.lastInsertID;
  }

  /// Inserts several model objects with one statement.
  ///
  /// Returns the number of rows inserted.
  Future<BigInt> createObjects(Iterable<T> items) =>
      createMany(items.map(toMap));

  /// Inserts several rows with one statement per [batchSize] rows.
  ///
  /// Every row must have the same columns. All batches run in one
  /// transaction. Returns the number of rows inserted.
  Future<BigInt> createMany(
    Iterable<Map<String, dynamic>> rows, {
    int batchSize = 500,
  }) async {
    if (batchSize < 1) {
      throw ArgumentError.value(batchSize, 'batchSize', 'Must be >= 1');
    }
    final list = rows.map(_withoutEmptyKey).toList();
    if (list.isEmpty) return BigInt.zero;
    return storage.transaction(() async {
      var affected = BigInt.zero;
      for (var start = 0; start < list.length; start += batchSize) {
        final end = start + batchSize < list.length
            ? start + batchSize
            : list.length;
        final query = QueryGenerator.insert(
          tableName,
          list.sublist(start, end),
        );
        final result = await storage.execute(query.sql, query.params);
        affected += result.affectedRows;
      }
      return affected;
    });
  }

  /// Inserts [data], or updates the existing row when a primary or unique
  /// key already exists (`INSERT ... ON DUPLICATE KEY UPDATE`).
  ///
  /// [updateColumns] lists the columns to update on conflict; by default all
  /// columns of [data] except the primary key.
  ///
  /// Returns the affected rows as reported by MySQL: 1 for an insert, 2 for
  /// an update and 0 when the existing row already had the same values.
  Future<BigInt> upsert(
    Map<String, dynamic> data, {
    List<String>? updateColumns,
  }) async {
    final row = _withoutEmptyKey(data);
    final columns =
        updateColumns ?? row.keys.where((k) => k != primaryKey).toList();
    final query = QueryGenerator.insert(tableName, [
      row,
    ], upsertColumns: columns.isEmpty ? [primaryKey] : columns);
    final result = await storage.execute(query.sql, query.params);
    return result.affectedRows;
  }

  /// Inserts or updates a model object. See [upsert].
  Future<BigInt> upsertObject(T item, {List<String>? updateColumns}) =>
      upsert(toMap(item), updateColumns: updateColumns);

  /// Updates a row with a new model object.
  ///
  /// - [id]: The ID of the row to update.
  /// - [item]: The new data as a model object.
  ///
  /// Returns the number of rows affected.
  Future<BigInt> updateObject(Object id, T item) => update(id, toMap(item));

  /// Updates a row with new data.
  ///
  /// The primary key column in [data] is ignored; the row is selected by [id].
  ///
  /// - [id]: The ID of the row to update.
  /// - [data]: A map of the new data.
  ///
  /// Returns the number of rows affected.
  Future<BigInt> update(Object id, Map<String, dynamic> data) {
    final values = Map<String, dynamic>.of(data)..remove(primaryKey);
    return updateWhere({primaryKey: id}, values);
  }

  /// Updates every row matching [conditions] with [data].
  ///
  /// Throws an [ArgumentError] when [conditions] is empty, to prevent
  /// updating the whole table by accident; run such a statement with
  /// [TarsierMySQLStorage.execute] instead.
  Future<BigInt> updateWhere(
    Map<String, dynamic> conditions,
    Map<String, dynamic> data,
  ) async {
    _requireConditions(conditions);
    final query = QueryGenerator.update(tableName, data, where: conditions);
    final result = await storage.execute(query.sql, query.params);
    return result.affectedRows;
  }

  /// Deletes a row by its ID.
  ///
  /// - [id]: The ID of the row to delete.
  Future<BigInt> delete(Object id) => deleteWhere({primaryKey: id});

  /// Deletes every row matching [conditions].
  ///
  /// Throws an [ArgumentError] when [conditions] is empty; use [emptyTable]
  /// to delete all rows.
  Future<BigInt> deleteWhere(Map<String, dynamic> conditions) async {
    _requireConditions(conditions);
    final query = QueryGenerator.delete(tableName, where: conditions);
    final result = await storage.execute(query.sql, query.params);
    return result.affectedRows;
  }

  /// Checks if a row exists in the table.
  ///
  /// - [conditions]: A map where the key is the column name, and the value is the value to match.
  ///
  /// Returns `true` if a matching row exists, otherwise `false`.
  Future<bool> exists(Map<String, dynamic> conditions) async {
    final params = <String, dynamic>{};
    final sql =
        'SELECT 1 FROM ${QueryGenerator.quote(tableName)}'
        '${QueryGenerator.whereClause(conditions, params)} LIMIT 1';
    final result = await storage.execute(sql, params);
    return result.numOfRows > 0;
  }

  /// Clears all rows from the table and resets the auto-increment value.
  Future<void> emptyTable() async {
    final table = QueryGenerator.quote(tableName);
    await storage.execute('DELETE FROM $table');
    await storage.execute('ALTER TABLE $table AUTO_INCREMENT = 1');
  }

  /// Retrieves the database instance from `TarsierMySQLStorage`.
  ///
  /// Returns the initialized [MySQLConnection] instance.
  Future<MySQLConnection> getDatabase() => storage.database;

  Future<List<Map<String, dynamic>>> _query(SqlQuery query) async {
    final result = await storage.execute(query.sql, query.params);
    return result.rows.map(storage.rowToMap).toList();
  }

  Map<String, dynamic> _withoutEmptyKey(Map<String, dynamic> data) {
    final key = data[primaryKey];
    if (data.containsKey(primaryKey) &&
        (key == null || key == 0 || key == '')) {
      return Map<String, dynamic>.of(data)..remove(primaryKey);
    }
    return data;
  }

  void _requireConditions(Map<String, dynamic> conditions) {
    if (conditions.isEmpty) {
      throw ArgumentError.value(conditions, 'conditions', 'Must not be empty');
    }
  }
}
