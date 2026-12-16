/// Low level SQL helpers used by backup and restore.
abstract final class SqlUtils {
  /// Escapes [value] as a single-quoted MySQL string literal.
  static String quoteString(String value) {
    final buffer = StringBuffer("'");
    for (final rune in value.runes) {
      switch (rune) {
        case 0x00:
          buffer.write(r'\0');
        case 0x08:
          buffer.write(r'\b');
        case 0x09:
          buffer.write(r'\t');
        case 0x0A:
          buffer.write(r'\n');
        case 0x0D:
          buffer.write(r'\r');
        case 0x1A:
          buffer.write(r'\Z');
        case 0x22:
          buffer.write(r'\"');
        case 0x27:
          buffer.write(r"\'");
        case 0x5C:
          buffer.write(r'\\');
        default:
          buffer.writeCharCode(rune);
      }
    }
    buffer.write("'");
    return buffer.toString();
  }

  /// Splits a SQL script into individual statements.
  ///
  /// Semicolons inside string literals, quoted identifiers and comments do
  /// not end a statement. Comments (`-- `, `#` and `/* */`) are removed, except
  /// MySQL executable comments (`/*! ... */`), which are kept. The
  /// `DELIMITER` client command is supported so scripts with stored routines
  /// or triggers can be restored.
  static List<String> splitStatements(String script) {
    final statements = <String>[];
    final current = StringBuffer();
    var delimiter = ';';
    final length = script.length;
    var i = 0;

    void flush() {
      final statement = current.toString().trim();
      if (statement.isNotEmpty) statements.add(statement);
      current.clear();
    }

    bool atLineStart() {
      // True when only spaces or tabs precede position i on its line.
      for (var j = i - 1; j >= 0; j--) {
        final c = script[j];
        if (c == '\n') return true;
        if (c != ' ' && c != '\t' && c != '\r') return false;
      }
      return true;
    }

    while (i < length) {
      final char = script[i];
      final next = i + 1 < length ? script[i + 1] : '';

      // DELIMITER command (must start a line).
      if ((char == 'D' || char == 'd') && atLineStart()) {
        final match = _delimiterPattern.matchAsPrefix(script, i);
        if (match != null) {
          flush();
          delimiter = match.group(1)!;
          i = match.end;
          continue;
        }
      }

      // Quoted strings and identifiers.
      if (char == "'" || char == '"' || char == '`') {
        final end = _skipQuoted(script, i, char);
        current.write(script.substring(i, end));
        i = end;
        continue;
      }

      // Line comments: "-- " (dash dash + whitespace) or "#".
      if ((char == '-' &&
              next == '-' &&
              (i + 2 >= length || _isWhitespace(script[i + 2]))) ||
          char == '#') {
        final newline = script.indexOf('\n', i);
        i = newline == -1 ? length : newline + 1;
        current.write('\n');
        continue;
      }

      // Block comments; executable comments (/*! */) are preserved.
      if (char == '/' && next == '*') {
        final close = script.indexOf('*/', i + 2);
        final end = close == -1 ? length : close + 2;
        if (i + 2 < length && script[i + 2] == '!') {
          current.write(script.substring(i, end));
        } else {
          current.write(' ');
        }
        i = end;
        continue;
      }

      // Statement delimiter.
      if (script.startsWith(delimiter, i)) {
        flush();
        i += delimiter.length;
        continue;
      }

      current.write(char);
      i++;
    }
    flush();
    return statements;
  }

  static final RegExp _delimiterPattern = RegExp(
    r'DELIMITER[ \t]+(\S+)[ \t]*(\r?\n|$)',
    caseSensitive: false,
  );

  static bool _isWhitespace(String c) =>
      c == ' ' || c == '\t' || c == '\n' || c == '\r';

  /// Returns the index just after the closing quote of the literal that
  /// starts at [start].
  static int _skipQuoted(String script, int start, String quote) {
    var i = start + 1;
    while (i < script.length) {
      final c = script[i];
      if (c == '\\' && quote != '`') {
        i += 2;
        continue;
      }
      if (c == quote) {
        // A doubled quote is an escaped quote.
        if (i + 1 < script.length && script[i + 1] == quote) {
          i += 2;
          continue;
        }
        return i + 1;
      }
      i++;
    }
    return script.length;
  }
}
