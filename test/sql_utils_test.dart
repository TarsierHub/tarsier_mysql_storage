import 'package:tarsier_mysql_storage/src/sql_utils.dart';
import 'package:test/test.dart';

void main() {
  group('SqlUtils.quoteString', () {
    test('escapes special characters', () {
      expect(SqlUtils.quoteString("it's"), r"'it\'s'");
      expect(SqlUtils.quoteString(r'a\b'), r"'a\\b'");
      expect(SqlUtils.quoteString('line1\nline2\r\t'), r"'line1\nline2\r\t'");
      expect(SqlUtils.quoteString('nul\u0000'), r"'nul\0'");
      expect(SqlUtils.quoteString('say "hi"'), r"""'say \"hi\"'""");
      expect(SqlUtils.quoteString('emoji 😀'), "'emoji 😀'");
    });
  });

  group('SqlUtils.splitStatements', () {
    test('splits on semicolons', () {
      expect(SqlUtils.splitStatements('SELECT 1; SELECT 2;\n\nSELECT 3'), [
        'SELECT 1',
        'SELECT 2',
        'SELECT 3',
      ]);
    });

    test('ignores semicolons inside strings and identifiers', () {
      const script =
          "INSERT INTO `a;b` VALUES ('x;y', \"z;w\", 'it''s;', "
          r"'esc\';');"
          '\nSELECT 2;';
      expect(SqlUtils.splitStatements(script), [
        "INSERT INTO `a;b` VALUES ('x;y', \"z;w\", 'it''s;', "
            r"'esc\';')",
        'SELECT 2',
      ]);
    });

    test('removes comments but keeps executable comments', () {
      const script =
          '-- header; comment\n'
          '# hash; comment\n'
          'SELECT 1; /* block; comment */ SELECT /*!40101 2 */;\n'
          'SELECT 3 -- trailing;\n;';
      expect(SqlUtils.splitStatements(script), [
        'SELECT 1',
        'SELECT /*!40101 2 */',
        'SELECT 3',
      ]);
    });

    test('a double dash without whitespace is not a comment', () {
      expect(SqlUtils.splitStatements('SELECT 5--2;'), ['SELECT 5--2']);
    });

    test('supports DELIMITER', () {
      const script =
          'DROP PROCEDURE IF EXISTS p;\n'
          'DELIMITER //\n'
          'CREATE PROCEDURE p() BEGIN SELECT 1; SELECT 2; END//\n'
          'DELIMITER ;\n'
          'CALL p();';
      expect(SqlUtils.splitStatements(script), [
        'DROP PROCEDURE IF EXISTS p',
        'CREATE PROCEDURE p() BEGIN SELECT 1; SELECT 2; END',
        'CALL p()',
      ]);
    });

    test('returns nothing for empty scripts', () {
      expect(SqlUtils.splitStatements('  \n -- only a comment\n'), isEmpty);
    });

    test('round trips quoted values', () {
      const value = "a'b\\c;d\n\"e\"";
      final statement = 'SELECT ${SqlUtils.quoteString(value)}';
      expect(SqlUtils.splitStatements('$statement;'), [statement]);
    });
  });
}
