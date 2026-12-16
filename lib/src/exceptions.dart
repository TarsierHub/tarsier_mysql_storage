/// Exception thrown by `tarsier_mysql_storage` for usage and state errors,
/// such as using the storage before it was initialized.
///
/// Errors reported by the MySQL server or driver are thrown as
/// `MySQLServerException` / `MySQLClientException` from `mysql_client`.
class TarsierMySQLException implements Exception {
  /// A description of the problem.
  final String message;

  /// Creates an exception with the given [message].
  const TarsierMySQLException(this.message);

  @override
  String toString() => 'TarsierMySQLException: $message';
}
