import 'dart:async';
import 'dart:io';

import 'package:mysql_client/mysql_client.dart';

import 'base_config.dart';
import 'base_table.dart';
import 'exceptions.dart';
import 'query_generator.dart';
import 'sql_utils.dart';
import 'version.dart';

/// Callback reporting the progress of a long running operation.
typedef ProgressCallback =
    void Function(int currentStep, int totalSteps, String message);

/// Singleton class for managing MySQL connections and automatic table creation
///
/// All statements sent through this class (and through [BaseTable]) are
/// executed one at a time on a single connection, so it is safe to start
/// several operations concurrently.
class TarsierMySQLStorage {
  TarsierMySQLStorage._privateConstructor();

  /// The singleton instance of `TarsierMySQLStorage`.
  static final TarsierMySQLStorage _instance =
      TarsierMySQLStorage._privateConstructor();

  /// Factory constructor to return the singleton instance.
  factory TarsierMySQLStorage() => _instance;

  static final Object _lockZoneKey = Object();
  static final Object _transactionZoneKey = Object();

  /// The connection configuration passed to [init].
  MySQLConfig? _config;

  /// The active MySQL connection instance.
  MySQLConnection? _database;

  /// Pending connection attempt, shared by concurrent callers.
  Future<MySQLConnection>? _connecting;

  /// Tail of the statement queue.
  Future<void> _queue = Future<void>.value();

  /// The configuration passed to [init], or `null` before initialization.
  MySQLConfig? get config => _config;

  /// Whether [init] was called and [close] has not been called since.
  bool get isInitialized => _config != null;

  /// Whether the connection is currently open.
  bool get isConnected => _database?.connected ?? false;

  /// Whether the current code runs inside [transaction].
  bool get inTransaction => Zone.current[_transactionZoneKey] == this;

  /// Initializes the database connection and creates the provided tables.
  ///
  /// - [config]: The `MySQLConfig` object with connection details.
  /// - [tables]: A list of `BaseTable` instances to create tables automatically.
  ///
  /// Calling [init] again closes the previous connection first.
  ///
  /// Example:
  /// ```dart
  /// await TarsierMySQLStorage.init(
  ///   MySQLConfig(
  ///     host: 'localhost',
  ///     port: 3306,
  ///     userName: 'root',
  ///     password: 'your_password',
  ///     databaseName: 'your_database',
  ///   ),
  ///   tables: [UserTable(), RoleTable()],
  /// );
  /// ```
  static Future<void> init(
    MySQLConfig config, {
    List<BaseTable> tables = const [],
  }) async {
    await _instance.close();
    _instance._config = config;
    try {
      await _instance._ensureConnected();
      // Create all tables in the provided list
      for (final table in tables) {
        await _instance.execute(table.createTableQuery);
      }
    } catch (_) {
      await _instance.close();
      rethrow;
    }
  }

  /// Returns the active MySQL connection.
  ///
  /// Reconnects first when the connection was lost and
  /// [MySQLConfig.autoReconnect] is enabled.
  ///
  /// Throws a [TarsierMySQLException] if the database has not been
  /// initialized.
  ///
  /// Prefer [execute] and [query]: statements sent directly to the returned
  /// connection are not queued with the other operations.
  ///
  /// Example:
  /// ```dart
  /// final db = await TarsierMySQLStorage().database;
  /// ```
  Future<MySQLConnection> get database => _ensureConnected();

  /// Executes a SQL statement and returns its raw result.
  ///
  /// [params] are bound to `:name` placeholders in [sql] and escaped.
  ///
  /// ```dart
  /// final result = await TarsierMySQLStorage()
  ///     .execute('UPDATE users SET active = :active', {'active': false});
  /// print(result.affectedRows);
  /// ```
  Future<IResultSet> execute(String sql, [Map<String, dynamic>? params]) {
    final normalized = params?.map(
      (key, value) => MapEntry(key, QueryGenerator.normalizeValue(value)),
    );
    return _synchronized(() async {
      final db = await _ensureConnected();
      return db.execute(sql, normalized);
    });
  }

  /// Runs a query and returns its rows as maps of column name to value.
  ///
  /// Values are strings unless [MySQLConfig.typedResults] is enabled.
  ///
  /// ```dart
  /// final rows = await TarsierMySQLStorage().query(
  ///   'SELECT * FROM users WHERE email LIKE :pattern',
  ///   {'pattern': '%@example.com'},
  /// );
  /// ```
  Future<List<Map<String, dynamic>>> query(
    String sql, [
    Map<String, dynamic>? params,
  ]) async {
    final result = await execute(sql, params);
    return result.rows.map(rowToMap).toList();
  }

  /// Converts a result row into a map, honoring [MySQLConfig.typedResults].
  Map<String, dynamic> rowToMap(ResultSetRow row) {
    return (_config?.typedResults ?? false) ? row.typedAssoc() : row.assoc();
  }

  /// Runs [action] inside a database transaction.
  ///
  /// The transaction is committed when [action] completes and rolled back
  /// when it throws. Other operations started while the transaction runs wait
  /// until it finishes. Calling [transaction] inside [action] joins the
  /// current transaction.
  ///
  /// ```dart
  /// await TarsierMySQLStorage().transaction(() async {
  ///   final id = await UserTable().create({'name': 'Ann'});
  ///   await ProfileTable().create({'user_id': id.toInt()});
  /// });
  /// ```
  Future<T> transaction<T>(FutureOr<T> Function() action) {
    if (inTransaction) return Future.sync(action);
    return _synchronized(() async {
      final db = await _ensureConnected();
      await db.execute('START TRANSACTION');
      try {
        final result = await runZoned(
          () => Future.sync(action),
          zoneValues: {_transactionZoneKey: this},
        );
        await db.execute('COMMIT');
        return result;
      } catch (_) {
        if (db.connected) {
          try {
            await db.execute('ROLLBACK');
          } catch (_) {
            // Keep the original error.
          }
        }
        rethrow;
      }
    });
  }

  /// Closes the active MySQL connection.
  ///
  /// Call [init] again to reconnect.
  ///
  /// Example:
  /// ```dart
  /// await TarsierMySQLStorage().close();
  /// ```
  Future<void> close() async {
    final db = _database;
    _database = null;
    _connecting = null;
    _config = null;
    if (db != null && db.connected) {
      try {
        await db.close();
      } catch (_) {
        // The socket may already be gone.
      }
    }
  }

  /// Creates the SQL dump of the database as a string.
  ///
  /// See [backup] for the parameters.
  Future<String> dump({
    bool includeDatabaseStructure = true,
    bool includeData = true,
    List<String>? tables,
    ProgressCallback? onProgress,
  }) async {
    final config = _requireConfig();
    final databaseName = config.databaseName;
    final quotedDb = QueryGenerator.quote(databaseName);
    final buffer = StringBuffer();
    var currentStep = 0;

    final fullTables = await execute('SHOW FULL TABLES');
    final baseTables = <String>[];
    final views = <String>[];
    for (final row in fullTables.rows) {
      final name = row.colAt(0);
      if (name == null) continue;
      if (tables != null && !tables.contains(name)) continue;
      if (row.numOfColumns > 1 && row.colAt(1) == 'VIEW') {
        views.add(name);
      } else {
        baseTables.add(name);
      }
    }

    final totalSteps =
        (includeDatabaseStructure ? 1 : 0) +
        baseTables.length * (includeData ? 2 : 1) +
        views.length;

    onProgress?.call(currentStep, totalSteps, 'Starting database backup...');

    buffer
      ..writeln('-- --------------------------------------------------------')
      ..writeln('-- Host:                         ${config.host}')
      ..writeln('-- Database:                     $databaseName')
      ..writeln('-- TarsierMySQLStorage Version:  $tarsierMySQLStorageVersion')
      ..writeln(
        '-- Generated:                    '
        '${QueryGenerator.formatDateTime(DateTime.now())}',
      )
      ..writeln('-- --------------------------------------------------------')
      ..writeln()
      ..writeln('SET NAMES utf8mb4;')
      ..writeln('SET FOREIGN_KEY_CHECKS = 0;')
      ..writeln();

    if (includeDatabaseStructure) {
      buffer
        ..writeln('-- Dumping database structure for $databaseName')
        ..writeln('DROP DATABASE IF EXISTS $quotedDb;')
        ..writeln('CREATE DATABASE IF NOT EXISTS $quotedDb;')
        ..writeln('USE $quotedDb;')
        ..writeln();
      currentStep++;
      onProgress?.call(currentStep, totalSteps, 'Database structure included.');
    }

    for (final table in baseTables) {
      final quoted = QueryGenerator.quote(table);
      onProgress?.call(
        currentStep,
        totalSteps,
        'Exporting table schema for: $table',
      );
      final schemaResult = await execute('SHOW CREATE TABLE $quoted');
      final createTableSQL = schemaResult.rows.first.colAt(1);
      buffer
        ..writeln('-- Table structure for $quoted')
        ..writeln('DROP TABLE IF EXISTS $quoted;')
        ..writeln('$createTableSQL;')
        ..writeln();
      currentStep++;

      if (!includeData) continue;

      onProgress?.call(
        currentStep,
        totalSteps,
        'Exporting table data for: $table',
      );
      final rowsResult = await execute('SELECT * FROM $quoted');
      if (rowsResult.numOfRows > 0) {
        buffer.writeln('-- Dumping data for table $quoted');
        final columnNames = rowsResult.cols
            .map((c) => QueryGenerator.quote(c.name))
            .join(', ');
        final prefix = 'INSERT INTO $quoted ($columnNames) VALUES\n';
        final batch = <String>[];
        var batchLength = 0;

        void flushBatch() {
          if (batch.isEmpty) return;
          buffer
            ..write(prefix)
            ..write(batch.join(',\n'))
            ..writeln(';');
          batch.clear();
          batchLength = 0;
        }

        for (final row in rowsResult.rows) {
          final values = <String>[];
          for (var i = 0; i < row.numOfColumns; i++) {
            final value = row.colAt(i);
            values.add(value == null ? 'NULL' : SqlUtils.quoteString(value));
          }
          final tuple = '(${values.join(', ')})';
          batch.add(tuple);
          batchLength += tuple.length;
          // Keep statements well below the default max_allowed_packet.
          if (batch.length >= _backupRowsPerInsert ||
              batchLength >= _backupBytesPerInsert) {
            flushBatch();
          }
        }
        flushBatch();
        buffer.writeln();
      }
      currentStep++;
      onProgress?.call(
        currentStep,
        totalSteps,
        'Table $table exported successfully.',
      );
    }

    for (final view in views) {
      final quoted = QueryGenerator.quote(view);
      onProgress?.call(currentStep, totalSteps, 'Exporting view: $view');
      final result = await execute('SHOW CREATE VIEW $quoted');
      final createViewSQL = (result.rows.first.colAt(1) ?? '').replaceFirst(
        _definerPattern,
        '',
      );
      buffer
        ..writeln('-- View structure for $quoted')
        ..writeln('DROP VIEW IF EXISTS $quoted;')
        ..writeln('$createViewSQL;')
        ..writeln();
      currentStep++;
    }

    buffer.writeln('SET FOREIGN_KEY_CHECKS = 1;');
    return buffer.toString();
  }

  /// Backs up the database by exporting all tables into a `.sql` file.
  ///
  /// - [backupPath]: The file path where the backup will be saved.
  /// - [includeDatabaseStructure]: Whether to include database creation commands.
  /// - [includeData]: Whether to export table rows (otherwise only schemas).
  /// - [tables]: Only export these tables or views; all when `null`.
  /// - [onProgress]: A callback that provides progress updates in the form (currentStep, totalSteps, message).
  Future<void> backup(
    String backupPath, {
    bool includeDatabaseStructure = true,
    bool includeData = true,
    List<String>? tables,
    ProgressCallback? onProgress,
  }) async {
    // Writing the file is one more step than the dump itself.
    var steps = 1;
    final sql = await dump(
      includeDatabaseStructure: includeDatabaseStructure,
      includeData: includeData,
      tables: tables,
      onProgress: onProgress == null
          ? null
          : (step, total, message) {
              steps = total + 1;
              onProgress(step, steps, message);
            },
    );
    onProgress?.call(steps - 1, steps, 'Writing backup to file...');
    final file = File(backupPath);
    await file.parent.create(recursive: true);
    await file.writeAsString(sql, flush: true);
    onProgress?.call(steps, steps, 'Database backup completed.');
  }

  /// Restores the database from a `.sql` file.
  ///
  /// - [backupPath]: The file path of the backup to restore from.
  /// - [onProgress]: A callback that provides progress updates in the form (currentStep, totalSteps, message).
  Future<void> restore(
    String backupPath, {
    ProgressCallback? onProgress,
  }) async {
    final file = File(backupPath);
    if (!file.existsSync()) {
      throw TarsierMySQLException('Backup file not found at $backupPath');
    }
    onProgress?.call(0, 1, 'Reading backup file...');
    final script = await file.readAsString();
    await restoreFromString(script, onProgress: onProgress);
  }

  /// Executes every statement of a SQL script, such as one made by [dump].
  ///
  /// Semicolons inside strings and comments are handled correctly.
  Future<void> restoreFromString(
    String script, {
    ProgressCallback? onProgress,
  }) async {
    final statements = SqlUtils.splitStatements(script);
    final totalSteps = statements.length;
    await _synchronized(() async {
      final db = await _ensureConnected();
      for (var i = 0; i < statements.length; i++) {
        onProgress?.call(
          i + 1,
          totalSteps,
          'Executing statement ${i + 1} of $totalSteps...',
        );
        await db.execute(statements[i]);
      }
    });
    onProgress?.call(totalSteps, totalSteps, 'Database restore completed.');
  }

  static const int _backupRowsPerInsert = 500;
  static const int _backupBytesPerInsert = 512 * 1024;
  static final RegExp _definerPattern = RegExp(
    r'DEFINER=`(?:[^`]|``)*`@`(?:[^`]|``)*`\s*',
  );

  MySQLConfig _requireConfig() {
    final config = _config;
    if (config == null) {
      throw const TarsierMySQLException(
        'Database not initialized. Call TarsierMySQLStorage.init first.',
      );
    }
    return config;
  }

  Future<MySQLConnection> _ensureConnected() {
    final MySQLConfig config;
    try {
      config = _requireConfig();
    } catch (e, s) {
      return Future.error(e, s);
    }
    final db = _database;
    if (db != null && db.connected) return Future.value(db);
    if (db != null && !config.autoReconnect) {
      return Future.error(
        const TarsierMySQLException(
          'The database connection was closed and autoReconnect is disabled.',
        ),
      );
    }
    return _connecting ??= _connect(config).whenComplete(() {
      _connecting = null;
    });
  }

  Future<MySQLConnection> _connect(MySQLConfig config) async {
    final connection = await MySQLConnection.createConnection(
      host: config.host,
      port: config.port,
      userName: config.userName,
      password: config.password,
      databaseName: config.databaseName,
      secure: config.secure,
      collation: config.collation,
    ).timeout(config.timeout);
    await connection.connect(timeoutMs: config.timeout.inMilliseconds);
    if (!identical(_config, config)) {
      // close() or init() was called while connecting.
      await connection.close();
      throw const TarsierMySQLException(
        'The connection was closed while connecting.',
      );
    }
    _database = connection;
    return connection;
  }

  /// Runs [action] after all previously queued statements completed.
  Future<T> _synchronized<T>(Future<T> Function() action) {
    if (Zone.current[_lockZoneKey] == this) return action();
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    return previous
        .then((_) {
          return runZoned(action, zoneValues: {_lockZoneKey: this});
        })
        .whenComplete(done.complete);
  }
}
