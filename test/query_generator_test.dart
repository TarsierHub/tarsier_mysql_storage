import 'package:tarsier_mysql_storage/tarsier_mysql_storage.dart';
import 'package:test/test.dart';

void main() {
  group('QueryGenerator.quote', () {
    test('quotes identifiers with backticks', () {
      expect(QueryGenerator.quote('users'), '`users`');
      expect(QueryGenerator.quote('db.users'), '`db`.`users`');
      expect(QueryGenerator.quote('*'), '*');
    });

    test('escapes embedded backticks', () {
      expect(QueryGenerator.quote('a`b'), '`a``b`');
    });

    test('rejects empty identifiers', () {
      expect(() => QueryGenerator.quote(' '), throwsArgumentError);
    });
  });

  group('QueryGenerator.normalizeValue', () {
    test('formats DateTime without a timezone suffix', () {
      final local = DateTime(2024, 1, 2, 3, 4, 5, 6);
      expect(QueryGenerator.normalizeValue(local), '2024-01-02 03:04:05.006');
      final utc = DateTime.utc(2024, 12, 31, 23, 59, 59);
      expect(QueryGenerator.normalizeValue(utc), '2024-12-31 23:59:59.000');
    });

    test('uses enum names and keeps other values', () {
      expect(QueryGenerator.normalizeValue(SortOrder.desc), 'desc');
      expect(QueryGenerator.normalizeValue(5), 5);
      expect(QueryGenerator.normalizeValue(null), isNull);
      expect(QueryGenerator.normalizeValue('x'), 'x');
    });
  });

  group('QueryGenerator.select', () {
    test('selects everything without conditions', () {
      final q = QueryGenerator.select('users');
      expect(q.sql, 'SELECT * FROM `users`');
      expect(q.params, isEmpty);
    });

    test('builds where, order, limit and offset', () {
      final q = QueryGenerator.select(
        'users',
        where: {
          'name': 'Ann',
          'deleted_at': null,
          'role': [1, 2],
        },
        columns: ['id', 'name'],
        orderBy: {'created_at': SortOrder.desc, 'id': SortOrder.asc},
        limit: 10,
        offset: 20,
      );
      expect(
        q.sql,
        'SELECT `id`, `name` FROM `users` WHERE `name` = :p0 AND '
        '`deleted_at` IS NULL AND `role` IN (:p1, :p2) '
        'ORDER BY `created_at` DESC, `id` ASC LIMIT 10 OFFSET 20',
      );
      expect(q.params, {'p0': 'Ann', 'p1': 1, 'p2': 2});
    });

    test('an empty list matches nothing', () {
      final q = QueryGenerator.select('users', where: {'id': <int>[]});
      expect(q.sql, 'SELECT * FROM `users` WHERE 1 = 0');
    });

    test('offset without limit uses the maximum limit', () {
      final q = QueryGenerator.select('users', offset: 5);
      expect(
        q.sql,
        'SELECT * FROM `users` LIMIT 18446744073709551615 OFFSET 5',
      );
    });

    test('rejects negative pagination values', () {
      expect(
        () => QueryGenerator.select('users', limit: -1),
        throwsArgumentError,
      );
      expect(
        () => QueryGenerator.select('users', offset: -1),
        throwsArgumentError,
      );
    });

    test('column names cannot inject SQL', () {
      final q = QueryGenerator.select(
        'users',
        where: {'name` = 1 OR 1=1 -- ': 'x'},
      );
      expect(q.sql, 'SELECT * FROM `users` WHERE `name`` = 1 OR 1=1 --` = :p0');
    });
  });

  group('QueryGenerator.count', () {
    test('counts with conditions', () {
      final q = QueryGenerator.count('users', where: {'active': true});
      expect(
        q.sql,
        'SELECT COUNT(*) AS `count` FROM `users` WHERE `active` = :p0',
      );
      expect(q.params, {'p0': true});
    });
  });

  group('QueryGenerator.insert', () {
    test('inserts a single row', () {
      final q = QueryGenerator.insert('users', [
        {'name': 'Ann', 'created_at': DateTime(2024, 5, 6)},
      ]);
      expect(
        q.sql,
        'INSERT INTO `users` (`name`, `created_at`) VALUES (:p0, :p1)',
      );
      expect(q.params, {'p0': 'Ann', 'p1': '2024-05-06 00:00:00.000'});
    });

    test('inserts many rows', () {
      final q = QueryGenerator.insert('users', [
        {'name': 'Ann', 'age': 30},
        {'age': 40, 'name': 'Bob'},
      ]);
      expect(
        q.sql,
        'INSERT INTO `users` (`name`, `age`) VALUES (:p0, :p1), (:p2, :p3)',
      );
      expect(q.params, {'p0': 'Ann', 'p1': 30, 'p2': 'Bob', 'p3': 40});
    });

    test('supports upserts', () {
      final q = QueryGenerator.insert(
        'users',
        [
          {'id': 1, 'name': 'Ann'},
        ],
        upsertColumns: ['name'],
      );
      expect(
        q.sql,
        'INSERT INTO `users` (`id`, `name`) VALUES (:p0, :p1) '
        'ON DUPLICATE KEY UPDATE `name` = VALUES(`name`)',
      );
    });

    test('rejects empty or mismatched rows', () {
      expect(() => QueryGenerator.insert('users', []), throwsArgumentError);
      expect(() => QueryGenerator.insert('users', [{}]), throwsArgumentError);
      expect(
        () => QueryGenerator.insert('users', [
          {'a': 1},
          {'b': 2},
        ]),
        throwsArgumentError,
      );
    });
  });

  group('QueryGenerator.update', () {
    test('binds values and conditions separately', () {
      final q = QueryGenerator.update(
        'users',
        {'name': 'New'},
        where: {'name': 'Old'},
      );
      expect(q.sql, 'UPDATE `users` SET `name` = :p0 WHERE `name` = :p1');
      expect(q.params, {'p0': 'New', 'p1': 'Old'});
    });

    test('rejects empty updates', () {
      expect(
        () => QueryGenerator.update('users', {}, where: {'id': 1}),
        throwsArgumentError,
      );
    });
  });

  group('QueryGenerator.delete', () {
    test('deletes with conditions', () {
      final q = QueryGenerator.delete('users', where: {'id': 3});
      expect(q.sql, 'DELETE FROM `users` WHERE `id` = :p0');
      expect(q.params, {'p0': 3});
    });
  });

  group('QueryGenerator.createTable', () {
    test('builds columns, constraints and options', () {
      final sql = QueryGenerator.createTable(
        'users',
        {'id': 'INT AUTO_INCREMENT PRIMARY KEY', 'email': 'VARCHAR(255)'},
        constraints: ['UNIQUE KEY uq_email (email)'],
        tableOptions: 'ENGINE=InnoDB',
      );
      expect(
        sql,
        'CREATE TABLE IF NOT EXISTS `users` (`id` INT AUTO_INCREMENT PRIMARY '
        'KEY, `email` VARCHAR(255), UNIQUE KEY uq_email (email)) ENGINE=InnoDB',
      );
    });

    test('requires a schema', () {
      expect(() => QueryGenerator.createTable('t', {}), throwsArgumentError);
    });
  });
}
