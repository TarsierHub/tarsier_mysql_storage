import 'dart:io';

import 'package:tarsier_mysql_storage/tarsier_mysql_storage.dart';
import 'package:test/test.dart';

/// Integration tests run against a real server when `MYSQL_HOST` is set.
///
/// Environment variables: MYSQL_HOST, MYSQL_PORT (3306), MYSQL_USER (root),
/// MYSQL_PASSWORD (empty), MYSQL_DATABASE (tarsier_mysql_storage_test),
/// MYSQL_SECURE (true).
void main() {
  group('without a connection', () {
    test('BaseTableModel.get reads properties', () {
      final user = User(name: 'Ann', email: 'ann@example.com');
      expect(user.get('name'), 'Ann');
      expect(() => user.get('missing'), throwsArgumentError);
    });

    test('table builds its CREATE TABLE statement', () {
      expect(
        UserTable().createTableQuery,
        'CREATE TABLE IF NOT EXISTS `users_test` ('
        '`id` INT AUTO_INCREMENT PRIMARY KEY, '
        '`name` VARCHAR(255) NOT NULL, '
        '`email` VARCHAR(255) NOT NULL, '
        '`created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP, '
        'UNIQUE KEY uq_users_test_email (email))',
      );
    });

    test('using the storage before init throws', () async {
      await TarsierMySQLStorage().close();
      expect(TarsierMySQLStorage().isInitialized, isFalse);
      expect(TarsierMySQLStorage().isConnected, isFalse);
      await expectLater(
        TarsierMySQLStorage().database,
        throwsA(isA<TarsierMySQLException>()),
      );
      await expectLater(
        UserTable().all(),
        throwsA(isA<TarsierMySQLException>()),
      );
    });

    test('config hides the password and supports copyWith', () {
      const config = MySQLConfig(
        host: 'h',
        userName: 'u',
        password: 'secret',
        databaseName: 'd',
      );
      expect(config.port, 3306);
      expect(config.toString(), isNot(contains('secret')));
      final copy = config.copyWith(port: 3307, typedResults: true);
      expect(copy.port, 3307);
      expect(copy.typedResults, isTrue);
      expect(copy.host, 'h');
    });
  });

  final host = Platform.environment['MYSQL_HOST'];
  group('with a MySQL server', () {
    final storage = TarsierMySQLStorage();
    final users = UserTable();

    setUpAll(() async {
      final env = Platform.environment;
      await TarsierMySQLStorage.init(
        MySQLConfig(
          host: host!,
          port: int.tryParse(env['MYSQL_PORT'] ?? '') ?? 3306,
          userName: env['MYSQL_USER'] ?? 'root',
          password: env['MYSQL_PASSWORD'] ?? '',
          databaseName: env['MYSQL_DATABASE'] ?? 'tarsier_mysql_storage_test',
          secure: env['MYSQL_SECURE'] != 'false',
          typedResults: true,
        ),
        tables: [users],
      );
    });

    setUp(() => users.emptyTable());

    tearDownAll(() async {
      if (storage.isInitialized) await users.dropTable();
      await storage.close();
    });

    test('CRUD', () async {
      final id = await users.createObject(
        User(name: 'Ann', email: 'ann@example.com'),
      );
      expect(id, greaterThan(BigInt.zero));

      final ann = await users.find(id.toInt());
      expect(ann?.name, 'Ann');

      await users.updateObject(
        id.toInt(),
        User(id: id.toInt(), name: 'Anna', email: 'a@x.com'),
      );
      expect((await users.find(id.toInt()))?.name, 'Anna');

      expect(await users.exists({'email': 'a@x.com'}), isTrue);
      expect(await users.delete(id.toInt()), BigInt.one);
      expect(await users.count(), 0);
    });

    test('filtering, sorting and pagination', () async {
      await users.createObjects([
        for (var i = 1; i <= 5; i++)
          User(name: 'user$i', email: 'u$i@example.com'),
      ]);
      expect(await users.count(), 5);
      expect(
        await users.count({
          'name': ['user1', 'user2'],
        }),
        2,
      );

      final page = await users.paginate(
        page: 2,
        perPage: 2,
        orderBy: {'name': SortOrder.desc},
      );
      expect(page.map((u) => u.name), ['user3', 'user2']);

      expect(await users.deleteWhere({'name': 'user5'}), BigInt.one);
      expect(() => users.deleteWhere({}), throwsArgumentError);
    });

    test('upsert', () async {
      await users.upsert({'name': 'Bob', 'email': 'bob@example.com'});
      await users.upsert({'name': 'Robert', 'email': 'bob@example.com'});
      final all = await users.all();
      expect(all, hasLength(1));
      expect(all.single.name, 'Robert');
    });

    test('transactions roll back on error', () async {
      await expectLater(
        storage.transaction(() async {
          await users.create({'name': 'Tx', 'email': 'tx@example.com'});
          throw StateError('fail');
        }),
        throwsStateError,
      );
      expect(await users.count(), 0);

      await storage.transaction(() async {
        await users.create({'name': 'Tx', 'email': 'tx@example.com'});
      });
      expect(await users.count(), 1);
    });

    test('concurrent operations are serialized', () async {
      await Future.wait([
        for (var i = 0; i < 20; i++)
          users.create({'name': 'c$i', 'email': 'c$i@example.com'}),
      ]);
      expect(await users.count(), 20);
    });

    test('backup and restore', () async {
      await users.create({'name': "O'Brien; x", 'email': 'ob@example.com'});
      final dir = await Directory.systemTemp.createTemp('tarsier_mysql');
      final path = '${dir.path}${Platform.pathSeparator}backup.sql';
      try {
        await storage.backup(
          path,
          includeDatabaseStructure: false,
          tables: [users.tableName],
        );
        await users.emptyTable();
        await storage.restore(path);
        final restored = await users.all();
        expect(restored.single.name, "O'Brien; x");
      } finally {
        await dir.delete(recursive: true);
      }
    });
  }, skip: host == null ? 'Set MYSQL_HOST to run integration tests' : false);
}

class UserTable extends BaseTable<User> {
  UserTable()
    : super(
        tableName: 'users_test',
        schema: User.schema,
        fromMap: User.fromMap,
        toMap: (user) => user.toMap(),
        constraints: ['UNIQUE KEY uq_users_test_email (email)'],
      );
}

class User extends BaseTableModel {
  final int? id;
  final String name;
  final String email;

  User({this.id, required this.name, required this.email});

  factory User.fromMap(Map<String, dynamic> map) => User(
    id: map['id'] is int ? map['id'] as int : int.tryParse('${map['id']}'),
    name: map['name'] as String,
    email: map['email'] as String,
  );

  @override
  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'email': email};

  static const Map<String, String> schema = {
    'id': 'INT AUTO_INCREMENT PRIMARY KEY',
    'name': 'VARCHAR(255) NOT NULL',
    'email': 'VARCHAR(255) NOT NULL',
    'created_at': 'TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP',
  };
}
