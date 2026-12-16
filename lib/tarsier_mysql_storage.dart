/// A Dart and Flutter compatible package for seamless MySQL database integration.
///
/// This package simplifies database management by providing:
/// - Cross-platform support for Dart and Flutter.
/// - Automatic table creation using a flexible schema.
/// - CRUD (Create, Read, Update, Delete) operations.
/// - Filtering, sorting, pagination, counting, bulk inserts and upserts.
/// - Transactions, raw queries, backup and restore.
/// - Clear table and reset auto-increment functionality.
/// - Easy-to-use abstraction for working with MySQL tables.
library;

export 'package:mysql_client/exception.dart'
    show
        MySQLException,
        MySQLServerException,
        MySQLClientException,
        MySQLProtocolException;
export 'package:mysql_client/mysql_client.dart'
    show MySQLConnection, IResultSet, ResultSetRow, ResultSetColumn;

export 'src/base_config.dart';
export 'src/base_table.dart';
export 'src/base_table_model.dart';
export 'src/exceptions.dart';
export 'src/query_generator.dart' show QueryGenerator, SqlQuery, SortOrder;
export 'src/tarsier_mysql_storage_base.dart';
export 'src/version.dart';
