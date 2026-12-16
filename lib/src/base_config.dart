/// Configuration class for MySQL database connection.
class MySQLConfig {
  /// The hostname or IP address of the MySQL server.
  final String host;

  /// The port of the MySQL server (default is usually 3306).
  final int port;

  /// The username to connect to the MySQL server.
  final String userName;

  /// The password to authenticate the MySQL user.
  final String password;

  /// The name of the database to connect to.
  final String databaseName;

  /// Whether to use a TLS (SSL) connection. Defaults to `true`.
  ///
  /// Set to `false` for local servers that do not have TLS enabled. Without
  /// TLS, the MySQL user must authenticate with `mysql_native_password`;
  /// `caching_sha2_password` (the MySQL 8 default) requires TLS.
  final bool secure;

  /// The connection collation. Defaults to `utf8mb4_general_ci`.
  final String collation;

  /// Timeout used when connecting and when waiting for the connection to
  /// become ready. Defaults to 10 seconds.
  final Duration timeout;

  /// Whether rows are returned with Dart types instead of strings.
  ///
  /// When `false` (the default, compatible with earlier versions), every
  /// column value passed to `fromMap` is a `String?`. When `true`, numeric
  /// columns are `int`/`double`, `TINYINT(1)` columns are `bool`, and other
  /// columns are `String`.
  final bool typedResults;

  /// Whether to reconnect automatically when the connection was lost.
  /// Defaults to `true`.
  final bool autoReconnect;

  /// Constructor for `MySQLConfig`.
  ///
  /// Example:
  /// ```dart
  /// MySQLConfig(
  ///   host: 'localhost',
  ///   port: 3306,
  ///   userName: 'root',
  ///   password: 'your_password',
  ///   databaseName: 'your_database',
  /// );
  /// ```
  const MySQLConfig({
    required this.host,
    this.port = 3306,
    required this.userName,
    required this.password,
    required this.databaseName,
    this.secure = true,
    this.collation = 'utf8mb4_general_ci',
    this.timeout = const Duration(seconds: 10),
    this.typedResults = false,
    this.autoReconnect = true,
  });

  /// Returns a copy of this configuration with the given fields replaced.
  MySQLConfig copyWith({
    String? host,
    int? port,
    String? userName,
    String? password,
    String? databaseName,
    bool? secure,
    String? collation,
    Duration? timeout,
    bool? typedResults,
    bool? autoReconnect,
  }) {
    return MySQLConfig(
      host: host ?? this.host,
      port: port ?? this.port,
      userName: userName ?? this.userName,
      password: password ?? this.password,
      databaseName: databaseName ?? this.databaseName,
      secure: secure ?? this.secure,
      collation: collation ?? this.collation,
      timeout: timeout ?? this.timeout,
      typedResults: typedResults ?? this.typedResults,
      autoReconnect: autoReconnect ?? this.autoReconnect,
    );
  }

  /// A readable description of this configuration; the password is hidden.
  @override
  String toString() =>
      'MySQLConfig(host: $host, port: $port, '
      'userName: $userName, databaseName: $databaseName, secure: $secure)';
}
