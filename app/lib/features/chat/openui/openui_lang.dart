// OpenUI Lang (https://www.openui.com/docs/openui-lang), the part Sora writes: one statement per line
// `name = Expression`, the statement `root` is drawn, names may be used before they are defined, values are strings,
// numbers, booleans, null, [lists], {maps}, references, $variables and calls (`@` = an action). A statement still being
// streamed (unbalanced brackets, an open string) is left out until it is complete, never shown as an error.

sealed class OuValue {
  const OuValue();
}

class OuStr extends OuValue {
  const OuStr(this.v);
  final String v;
}

class OuNum extends OuValue {
  const OuNum(this.v);
  final num v;
}

class OuBool extends OuValue {
  const OuBool(this.v);
  final bool v;
}

class OuNull extends OuValue {
  const OuNull();
}

class OuList extends OuValue {
  const OuList(this.items);
  final List<OuValue> items;
}

class OuMap extends OuValue {
  const OuMap(this.entries);
  final Map<String, OuValue> entries;
}

/// Another statement, by name.
class OuRef extends OuValue {
  const OuRef(this.name);
  final String name;
}

/// A `$variable` (form fields, `@Set`).
class OuVar extends OuValue {
  const OuVar(this.name);
  final String name;
}

/// `Name(args)`: a component, or with `@` an action.
class OuCall extends OuValue {
  const OuCall(this.name, this.args, {this.action = false});
  final String name;
  final List<OuValue> args;
  final bool action;
}

class OuProgram {
  const OuProgram(this.statements, this.root);
  final Map<String, OuValue> statements;

  /// What is drawn: `root`, else the first statement that is a component.
  final String? root;

  /// `v` with references followed (null = not defined yet, or a loop).
  OuValue? resolve(OuValue v, [int depth = 0]) {
    if (depth > 32) return null;
    return v is OuRef ? (statements[v.name] == null ? null : resolve(statements[v.name]!, depth + 1)) : v;
  }
}

OuProgram parseOpenUi(String src) {
  final statements = <String, OuValue>{};
  String? firstComponent;
  for (final st in _split(src)) {
    try {
      final p = _Parser(st.$2);
      final v = p.expr();
      if (!p.atEnd) continue; // trailing junk: not a statement yet
      statements[st.$1] = v; // the last definition wins
      if (firstComponent == null && v is OuCall && !v.action) firstComponent = st.$1;
    } on _Incomplete {
      continue;
    } on FormatException {
      continue;
    }
  }
  return OuProgram(statements, statements.containsKey('root') ? 'root' : firstComponent);
}

/// `name = …` statements; a statement goes on over line breaks inside brackets or a string. The last one is dropped
/// when it ends inside them (still streaming).
Iterable<(String, String)> _split(String src) sync* {
  final head = RegExp(r'^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=(?!=)');
  var depth = 0, inStr = false, esc = false;
  final cur = StringBuffer();
  void feed(String line) {
    for (final ch in line.split('')) {
      if (inStr) {
        if (esc) {
          esc = false;
        } else if (ch == r'\') {
          esc = true;
        } else if (ch == '"') {
          inStr = false;
        }
      } else if (ch == '"') {
        inStr = true;
      } else if ('([{'.contains(ch)) {
        depth++;
      } else if (')]}'.contains(ch)) {
        depth--;
      }
    }
  }

  for (final line in src.split('\n')) {
    if (cur.isEmpty) {
      if (!head.hasMatch(line)) continue; // comments, fences, prose
      cur.write(line);
    } else {
      cur.write('\n$line');
    }
    feed(line);
    if (depth <= 0 && !inStr) {
      final m = head.firstMatch(cur.toString())!;
      yield (m.group(1)!, cur.toString().substring(m.end));
      cur.clear();
      depth = 0;
    }
  }
}

class _Incomplete implements Exception {}

class _Parser {
  _Parser(this.s);
  final String s;
  int i = 0;

  bool get atEnd {
    _ws();
    return i >= s.length;
  }

  void _ws() {
    while (i < s.length && ' \t\r\n'.contains(s[i])) {
      i++;
    }
  }

  String _peek() {
    _ws();
    if (i >= s.length) throw _Incomplete();
    return s[i];
  }

  void _eat(String c) {
    if (_peek() != c) throw FormatException('expected $c at $i');
    i++;
  }

  String _ident() {
    final m = RegExp(r'[A-Za-z_][A-Za-z0-9_]*').matchAsPrefix(s, i);
    if (m == null) throw FormatException('name expected at $i');
    i = m.end;
    return m.group(0)!;
  }

  OuValue expr() {
    final c = _peek();
    if (c == '"') return OuStr(_string());
    if (c == '[') return OuList(_items(']'));
    if (c == '{') return _map();
    if (c == r'$') {
      i++;
      return OuVar(_ident());
    }
    if (c == '@') {
      i++;
      final name = _ident();
      return OuCall(name, _peek() == '(' ? _items(')', open: '(') : const [], action: true);
    }
    final n = RegExp(r'-?\d+(\.\d+)?').matchAsPrefix(s, i);
    if (n != null) {
      i = n.end;
      return OuNum(num.parse(n.group(0)!));
    }
    final name = _ident();
    switch (name) {
      case 'true':
        return const OuBool(true);
      case 'false':
        return const OuBool(false);
      case 'null':
        return const OuNull();
    }
    if (i < s.length && s[i] == '(') return OuCall(name, _items(')', open: '('));
    // `Action([...])` is the one call written without @ (a list of actions)
    return OuRef(name);
  }

  List<OuValue> _items(String close, {String open = '['}) {
    _eat(open);
    final out = <OuValue>[];
    while (_peek() != close) {
      out.add(expr());
      if (_peek() == ',') {
        i++;
      } else if (_peek() != close) {
        throw FormatException(', or $close expected at $i');
      }
    }
    i++;
    return out;
  }

  OuValue _map() {
    _eat('{');
    final out = <String, OuValue>{};
    while (_peek() != '}') {
      final key = _peek() == '"' ? _string() : _ident();
      _eat(':');
      out[key] = expr();
      if (_peek() == ',') i++;
    }
    i++;
    return OuMap(out);
  }

  String _string() {
    _eat('"');
    final b = StringBuffer();
    while (true) {
      if (i >= s.length) throw _Incomplete();
      final ch = s[i++];
      if (ch == '"') return b.toString();
      if (ch == r'\') {
        if (i >= s.length) throw _Incomplete();
        final e = s[i++];
        b.write(switch (e) {
          'n' => '\n',
          't' => '\t',
          _ => e,
        });
      } else {
        b.write(ch);
      }
    }
  }
}
