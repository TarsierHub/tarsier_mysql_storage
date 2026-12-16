import 'dart:io';

import 'package:tarsier_mysql_storage/tarsier_mysql_storage.dart';

/// Run with:
/// ```bash
/// MYSQL_HOST=localhost MYSQL_USER=root MYSQL_PASSWORD=secret dart run example/main.dart
/// ```
Future<void> main() async {
  final env = Platform.environment;

  // Initialize the database and tables
  await TarsierMySQLStorage.init(
    MySQLConfig(
      host: env['MYSQL_HOST'] ?? 'localhost',
      port: int.tryParse(env['MYSQL_PORT'] ?? '') ?? 3306,
      userName: env['MYSQL_USER'] ?? 'root',
      password: env['MYSQL_PASSWORD'] ?? '',
      databaseName: env['MYSQL_DATABASE'] ?? 'tarsier_mysql_storage',
      secure: env['MYSQL_SECURE'] != 'false',
    ),
    tables: [
      UserTable(),
      RoleTable(),
      // Add more table class that extends BaseTable
    ],
  );

  final storage = TarsierMySQLStorage();
  final userTable = UserTable();

  // Insert a user
  final userId = await userTable.createObject(
    User(name: 'John Doe', email: 'john@gmail.com', createdAt: DateTime.now()),
  );
  print('Inserted user with ID: $userId');

  // Insert several users with one statement
  await userTable.createObjects([
    User(name: 'Jane Doe', email: 'jane@gmail.com', createdAt: DateTime.now()),
    User(
      name: 'Juan Dela Cruz',
      email: 'juan@gmail.com',
      createdAt: DateTime.now(),
    ),
  ]);

  // Fetch all users, newest first
  final users = await userTable.all(orderBy: {'id': SortOrder.desc});
  for (final user in users) {
    print('User: ${user.id}, ${user.name}, Email: ${user.email}');
  }

  // Filter, count and paginate
  final does = await userTable.where({
    'name': ['John Doe', 'Jane Doe'],
  });
  print('Does: ${does.length}, total users: ${await userTable.count()}');
  final firstPage = await userTable.paginate(page: 1, perPage: 10);
  print('First page has ${firstPage.length} users');

  // Update a user
  await userTable.updateObject(
    userId.toInt(),
    User(name: 'Sam Doe', email: 'sam@gmail.com', createdAt: DateTime.now()),
  );

  // Check if a user exists
  final exists = await userTable.exists({'name': 'Juan Dela Cruz'});
  print('User exists: $exists');

  // Run several statements atomically
  await storage.transaction(() async {
    await RoleTable().create({'name': 'admin', 'created_at': DateTime.now()});
    await userTable.update(userId.toInt(), {'name': 'Sam Admin'});
  });

  // Raw queries
  final rows = await storage.query(
    'SELECT name FROM users WHERE email LIKE :pattern',
    {'pattern': '%@gmail.com'},
  );
  print('Raw rows: $rows');

  // Backup the database to a file
  await storage.backup(
    'backup.sql',
    onProgress: (currentStep, totalSteps, message) {
      final percentage = (currentStep / totalSteps * 100).toStringAsFixed(1);
      print('$message ($currentStep / $totalSteps, $percentage%)');
    },
  );

  // Restore .sql file into database
  await storage.restore(
    'backup.sql',
    onProgress: (currentStep, totalSteps, message) {
      final percentage = (currentStep / totalSteps * 100).toStringAsFixed(1);
      print('$message ($currentStep / $totalSteps, $percentage%)');
    },
  );

  print('Users after restore: ${await userTable.count()}');
  await storage.close();
}

class UserTable extends BaseTable<User> {
  UserTable()
    : super(
        tableName: User.tableName,
        schema: User.schema,
        fromMap: (map) => User.fromMap(map),
        toMap: (user) => user.toMap(),
      );
}

class RoleTable extends BaseTable<Role> {
  RoleTable()
    : super(
        tableName: Role.tableName,
        schema: Role.schema,
        fromMap: (map) => Role.fromMap(map),
        toMap: (role) => role.toMap(),
      );
}

class User extends BaseTableModel {
  final int? id;
  final String name;
  final String email;
  final DateTime createdAt;

  User({
    this.id,
    required this.name,
    required this.email,
    required this.createdAt,
  });

  // Without `typedResults: true`, every value arrives as a String.
  factory User.fromMap(Map<String, dynamic> map) {
    return User(
      id: int.tryParse('${map['id']}'),
      name: map['name'] as String,
      email: map['email'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  @override
  Map<String, dynamic> toMap() {
    return {'id': id, 'name': name, 'email': email, 'created_at': createdAt};
  }

  static const String tableName = 'users';

  static Map<String, String> get schema => {
    'id': 'INT AUTO_INCREMENT PRIMARY KEY',
    'name': 'VARCHAR(255) NOT NULL',
    'email': 'VARCHAR(255) NOT NULL',
    'created_at': 'TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP',
  };
}

class Role extends BaseTableModel {
  final int? id;
  final String name;
  final DateTime createdAt;

  Role({this.id, required this.name, required this.createdAt});

  factory Role.fromMap(Map<String, dynamic> map) {
    return Role(
      id: int.tryParse('${map['id']}'),
      name: map['name'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  @override
  Map<String, dynamic> toMap() {
    return {'id': id, 'name': name, 'created_at': createdAt};
  }

  static const String tableName = 'roles';

  static Map<String, String> get schema => {
    'id': 'INT AUTO_INCREMENT PRIMARY KEY',
    'name': 'VARCHAR(255) NOT NULL',
    'created_at': 'TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP',
  };
}
