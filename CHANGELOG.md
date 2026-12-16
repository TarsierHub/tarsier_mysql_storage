## 1.1.0

### Added
- Querying: `where`, `whereMaps`, `find`, `count`, `paginate`, and sorting
  (`orderBy` with `SortOrder`) / `limit` / `offset` on `all`.
- Condition maps support `null` (`IS NULL`) and lists (`IN (...)`).
- Writing: `createMany` / `createObjects` (bulk insert), `upsert` /
  `upsertObject` (`ON DUPLICATE KEY UPDATE`), `updateWhere`, `deleteWhere`,
  `dropTable`.
- `BaseTable` options: `primaryKey` (non-`id` and non-integer keys),
  `constraints` (unique keys, foreign keys) and `tableOptions`.
- `TarsierMySQLStorage.transaction`, `execute`, `query`, `dump`,
  `restoreFromString`, `isInitialized`, `isConnected`, `config`.
- `MySQLConfig` options: `secure`, `collation`, `timeout`, `typedResults`
  (rows with Dart types instead of strings), `autoReconnect`; `port` now
  defaults to 3306; `copyWith`; `toString` hides the password.
- Backup options `includeData` and `tables`; views are exported too.
- `TarsierMySQLException`, and re-exports of the `mysql_client` types used in
  the API (`MySQLConnection`, `IResultSet`, `ResultSetRow`, exceptions).

### Fixed
- `update` / `updateObject` crashed when the map contained an integer `id`.
- Table and column names are now quoted, so reserved words work and names
  cannot inject SQL.
- `get` with an empty map produced invalid SQL.
- `DateTime` values (UTC included) are stored in a format MySQL accepts.
- Restore no longer breaks on semicolons inside strings or comments, and
  supports `DELIMITER`.
- Backups escape backslashes, newlines and NUL bytes correctly, drop existing
  tables before recreating them, disable foreign key checks while restoring,
  and report the real package version.
- Concurrent operations on the shared connection are now queued instead of
  interleaving on the socket.
- Calling `init` again closes the previous connection; a failed `init` no
  longer leaves a half-open connection.

### Changed
- The package no longer depends on the Flutter SDK; it works in pure Dart
  and Flutter apps alike.
- Minimum Dart SDK is now 3.8.
- `update`, `updateObject`, `delete` take `Object` ids (was `int`).
- `getDatabase` returns a non-nullable `MySQLConnection`, and
  `createTable`'s connection argument is optional.
- An inserted row's `null`/`0` primary key is left out so `AUTO_INCREMENT`
  assigns it.
- Backups write multi-row `INSERT` statements (much smaller and faster).

## 1.0.3
- Updated dependency versions to latest stable releases
- Improved Dart 3 analysis and linting configuration
- Bumped compatibility with all Dart 3.x SDKs


## 1.0.2

- Added `backup` and `restore` database functionality
- Updated `README` to add more details about the enhancement
- Fixed some minor bugs

## 1.0.1

- Fixed issue on `Pass static analysis` report

## 1.0.0

- Initial release of `tarsier_mysql_storage`.
- Supports shared functionality for Dart and Flutter environments.
- Added `BaseTable` for dynamic MySQL table management.
- Implemented database CRUD operations with auto table creation.
- Added support for table clearing and auto-increment reset.
- Conditional imports for Dart and Flutter compatibility.
