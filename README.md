
<p align="center">
  <a href="https://pub.dev/packages/tarsier_mysql_storage">
    <img height="260" src="https://raw.githubusercontent.com/marianz-bonfire/tarsier_mysql_storage/master/assets/logo.png">
  </a>
  <h1 align="center">Tarsier MySQL Storage</h1>
</p>

<p align="center">
  <a href="https://pub.dev/packages/tarsier_mysql_storage">
    <img src="https://img.shields.io/pub/v/tarsier_mysql_storage?label=pub.dev&labelColor=333940&logo=dart">
  </a>
  <a href="https://pub.dev/packages/tarsier_mysql_storage/score">
    <img src="https://img.shields.io/pub/points/tarsier_mysql_storage?color=2E8B57&label=pub%20points">
  </a>
  <a href="https://github.com/marianz-bonfire/tarsier_mysql_storage/actions/workflows/dart.yml">
    <img src="https://github.com/marianz-bonfire/tarsier_mysql_storage/actions/workflows/dart.yml/badge.svg">
  </a>
  <a href="https://tarsier-marianz.blogspot.com">
    <img src="https://img.shields.io/static/v1?label=website&message=tarsier-marianz&labelColor=135d34&logo=blogger&logoColor=white&color=fd3a13">
  </a>
</p>

<p align="center">
  <a href="https://pub.dev/documentation/tarsier_mysql_storage/latest/">Documentation</a> •
  <a href="https://github.com/marianz-bonfire/tarsier_mysql_storage/issues">Issues</a> •
  <a href="https://github.com/marianz-bonfire/tarsier_mysql_storage/tree/master/example">Example</a> •
  <a href="https://github.com/marianz-bonfire/tarsier_mysql_storage/blob/master/LICENSE">License</a> •
  <a href="https://pub.dev/packages/tarsier_mysql_storage">Pub.dev</a>
</p>


A simple and flexible library for managing MySQL databases (*using mysql_client package*) in Dart and Flutter applications. It simplifies database operations with reusable abstractions for tables and models, making it easy to build scalable and maintainable applications.

## ✨ Features

- **Easy Database Management**: Initialize and manage MySQL databases effortlessly.
- **Dynamic Tables**: Define table schemas dynamically with support for CRUD operations.
- **Model Mapping**: Seamlessly map database rows to model objects.
- **Cross-Platform**:  Works seamlessly in Dart and Flutter environments.
- **MySQL database** integration using the `mysql_client` package.
- **Dynamic table** management with `BaseTable`.
- **Automated table creation** and schema management.
- **CRUD operations** with safe, parameterized query generation.
- **Filtering, sorting, pagination and counting** (`where`, `paginate`, `count`).
- **Bulk inserts and upserts** (`createMany`, `upsert`).
- **Transactions** and **raw queries**.
- **Backup and restore** with progress reporting.
- Clear table and reset auto-increment support.

## 🚀 Getting Started

Add the package to your `pubspec.yaml`:
```yaml
dependencies:
  tarsier_mysql_storage: ^1.1.0
```
Run the following command:
```bash
dart pub get   # or: flutter pub get
```

> This package uses `dart:io` sockets, so it runs on Android, iOS, Windows,
> macOS and Linux (not on the web).


## 📒 Usage
- ### Define a Model
  💡Using this package is similar with [tarsier_local_storage](https://pub.dev/packages/tarsier_local_storage) package.

Create a class that extends `BaseTableModel` to represent a database entity:
```dart
import 'package:tarsier_mysql_storage/tarsier_mysql_storage.dart';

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

  factory User.fromMap(Map<String, dynamic> map) {
    return User(
      // Values are strings unless `typedResults: true` is set in MySQLConfig.
      id: int.tryParse('${map['id']}'),
      name: map['name'] as String,
      email: map['email'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'created_at': createdAt, // DateTime values are converted for MySQL
    };
  }

  static const String tableName = 'users';

  static Map<String, String> get schema => {
        'id': 'INT AUTO_INCREMENT PRIMARY KEY',
        'name': 'VARCHAR(255)  NOT NULL',
        'email': 'VARCHAR(255)  NOT NULL',
        'created_at': 'TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP',
      };
}
```
- ### Define a Table
Create a table class by extending BaseTable:
```dart
import 'package:tarsier_mysql_storage/tarsier_mysql_storage.dart';

import 'user_model.dart';

class UserTable extends BaseTable<User> {
  UserTable()
      : super(
          tableName: User.tableName,
          schema: User.schema,
          fromMap: (map) => User.fromMap(map),
          toMap: (user) => user.toMap(),
        );
}
```
- ### Initialize the Database
Initialize the database and pass the table definitions:
```dart
void main() async {
  // Initialize the database and tables
  await TarsierMySQLStorage.init(
    MySQLConfig(
      host: 'localhost',
      port: 3306,
      userName: 'root',
      password: 'password',
      databaseName: 'tarsier_mysql_storage',
      // secure: true,          // TLS, required by MySQL 8's default auth
      // typedResults: true,    // rows with int/double/bool instead of strings
    ),
    tables: [
      UserTable(),
      RoleTable(),
    ],
  );
  // Ensure the table exists
  // But, not necessary to call this `createTable` because creation
  // of tables is called on `init` function
  //await userTable.createTable(db);

  final userTable = UserTable();
  // Insert a user
  final userId = await userTable.createObject(
    User(name: 'John Doe', email: 'john@gmail.com', createdAt: DateTime.now()),
  );
  print('Inserted user with ID: $userId');

  // Fetch all users
  final users = await userTable.all();
  for (var user in users) {
    print('User: ${user.name}, Email: ${user.email}');
  }

  // Update a user
  await userTable.updateObject(
      userId.toInt(), // id to be updated
      User(name: 'Sam Doe', email: 'sam@gmail.com', createdAt: DateTime.now()),
  );

  // Check if a user exists
  final exists = await userTable.exists({'name': 'Juan Dela Cruz'});
  print('User exists: $exists');
}
```
NOTE: Above code uses `createObject` and `updateObject` that inserts a model object into the database. But there is an alternative way on inserting/updating data using a raw map of data into the database.
<details>
  <summary> Key Differences Between `createObject` and `create`, `updateObject` and `update`.</summary>
  
| **Function**         | **Purpose**                                                                                   | **When to Use**                                                                                     |
|-----------------------|-----------------------------------------------------------------------------------------------|-----------------------------------------------------------------------------------------------------|
| `createObject`        | Inserts a model object into the database.                                                    | Use when working with strongly typed model classes.                                                |
| `create`              | Inserts a raw map of data into the database.                                                 | Use when working with dynamic or non-typed data, or when data comes directly from an API or user.   |
| `updateObject`        | Updates a database row using a model object.                                                 | Use when you have a complete, strongly typed object with the updated data.                         |
| `update`              | Updates a database row using a raw map.                                                      | Use when you have dynamic or partial data, or don't want to rely on model objects.                 |

</details>

- ### Query, Filter and Paginate
Condition maps match columns by equality; a `null` value matches `IS NULL` and a `List` matches `IN (...)`. Table and column names are quoted and values are always bound as parameters.
```dart
final userTable = UserTable();

final user = await userTable.find(1);                        // by primary key
final admins = await userTable.where(
  {'role_id': [1, 2], 'deleted_at': null},
  orderBy: {'created_at': SortOrder.desc},
  limit: 10,
);
final page = await userTable.paginate(page: 2, perPage: 20);
final total = await userTable.count({'active': 1});
final names = await userTable.whereMaps({}, columns: ['id', 'name']);
```

- ### Bulk Insert, Upsert, Update and Delete Many
```dart
await userTable.createObjects([userA, userB, userC]);       // one statement
await userTable.upsert({'email': 'ann@example.com', 'name': 'Ann'}); // needs a unique key
await userTable.updateWhere({'role_id': 3}, {'active': 0});
await userTable.deleteWhere({'active': 0});
```

- ### Table Options
```dart
class PostTable extends BaseTable<Post> {
  PostTable()
      : super(
          tableName: 'posts',
          schema: Post.schema,
          fromMap: Post.fromMap,
          toMap: (post) => post.toMap(),
          primaryKey: 'uuid',                       // default: 'id'
          constraints: [
            'UNIQUE KEY uq_posts_slug (slug)',
            'FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE',
          ],
          tableOptions: 'ENGINE=InnoDB DEFAULT CHARSET=utf8mb4',
        );
}
```

- ### Transactions and Raw Queries
```dart
final storage = TarsierMySQLStorage();

// Commits when the callback completes, rolls back when it throws.
await storage.transaction(() async {
  final id = await UserTable().create({'name': 'Ann', 'email': 'ann@example.com'});
  await ProfileTable().create({'user_id': id.toInt()});
});

final rows = await storage.query(
  'SELECT name FROM users WHERE email LIKE :pattern',
  {'pattern': '%@example.com'},
);
final result = await storage.execute('UPDATE users SET active = :a', {'a': 1});
print(result.affectedRows);
```
Operations on the shared connection run one at a time, so it is safe to start several of them concurrently (for example with `Future.wait`).

- ### Backup the Database
The `backup` function saves the current database structure and data to a `.sql` file. You can optionally include database-level commands like `DROP DATABASE`, `CREATE DATABASE`, and `USE`.

Additionally, the `onProgress` callback provides updates about the current step, total steps, and a message describing the ongoing process.

```dart
  final storage = TarsierMySQLStorage();

  await storage.backup(
    'backup.sql',
    includeDatabaseStructure: true, // Include database DROP, CREATE, and USE commands
    includeData: true,              // false exports only the table schemas
    // tables: ['users', 'roles'],  // only some tables (all by default)
    onProgress: (currentStep, totalSteps, message) {
      final percentage = (currentStep / totalSteps * 100).toStringAsFixed(1);
      print('$message ($currentStep / $totalSteps, $percentage%)');
    },
  );
```

- ### Restore the Database
The `restore` function restores a previously backed-up database from a `.sql` file. The `onProgress` callback provides updates about the current step, total steps, and the statement being executed.

```dart
  final storage = TarsierMySQLStorage();

  await storage.restore(
    'backup.sql',
    onProgress: (currentStep, totalSteps, message) {
      final percentage = (currentStep / totalSteps * 100).toStringAsFixed(1);
      print('$message ($currentStep / $totalSteps, $percentage%)');
    },
  );
```
Use `storage.dump()` to get the backup as a `String`, and `storage.restoreFromString(sql)` to run a script you already have in memory. Restore understands semicolons inside strings and comments, and `DELIMITER` blocks.

On backup and restore operations with `onProgress` callback has its benefits;
  - `Real-Time Feedback`: Keeps the user informed about the progress of long-running operations.
  - `Error Localization`: If an error occurs during the operation, the progress updates make it easier to identify the problematic step or SQL statement.
  - `Enhanced User Experience`: Ideal for integrating with a UI (e.g., showing progress bars or logs in a Flutter app).

## 📸 Example Screenshots

|       Home Screen         |          Notes Screen           |   Users Screen         |   Products  Screen         |   Categories Screen         |
| :------------------------: | :--------------------------------: | :--------------------------: | :--------------------------: | :--------------------------: |
| ![Home Screen][home-image] | ![Notes Screen][notes-image] | ![Users Screen][users-image] | ![Products Screen][products-image] | ![Categories Screen][categories-image] |

[home-image]: https://raw.githubusercontent.com/marianz-bonfire/tarsier_mysql_storage/master/assets/home.png
[notes-image]: https://raw.githubusercontent.com/marianz-bonfire/tarsier_mysql_storage/master/assets/notes.png
[users-image]: https://raw.githubusercontent.com/marianz-bonfire/tarsier_mysql_storage/master/assets/users.png
[products-image]: https://raw.githubusercontent.com/marianz-bonfire/tarsier_mysql_storage/master/assets/products.png
[categories-image]: https://raw.githubusercontent.com/marianz-bonfire/tarsier_mysql_storage/master/assets/categories.png



## 🎖️ License
This project is licensed under the [MIT License](https://mit-license.org/). See the LICENSE file for details.
## 🐞 Contributing
Contributions are welcome! Please submit a pull request or file an issue for any bugs or feature requests
on [GitHub](https://github.com/marianz-bonfire/tarsier_mysql_storage).