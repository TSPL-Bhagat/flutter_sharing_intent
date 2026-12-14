import 'dart:convert';

/// A phone number or email address of a [SharedContact], with its label
/// (`home`, `work`, `cell`, ...) when the vCard gave one.
class SharedContactValue {
  const SharedContactValue(this.value, {this.label});

  final String value;
  final String? label;

  @override
  String toString() => label == null ? value : '$value ($label)';

  @override
  bool operator ==(Object other) =>
      other is SharedContactValue &&
      other.value == value &&
      other.label == label;

  @override
  int get hashCode => Object.hash(value, label);
}

/// A contact read from a shared vCard (`.vcf`) file. See
/// [SharedFile.readContacts] and [SharedContact.parseVCards].
class SharedContact {
  const SharedContact({
    this.displayName,
    this.givenName,
    this.familyName,
    this.organization,
    this.jobTitle,
    this.note,
    this.phones = const [],
    this.emails = const [],
    this.addresses = const [],
  });

  /// The formatted name (`FN`), or one built from the name parts.
  final String? displayName;
  final String? givenName;
  final String? familyName;
  final String? organization;
  final String? jobTitle;
  final String? note;
  final List<SharedContactValue> phones;
  final List<SharedContactValue> emails;

  /// Postal addresses as one readable line each.
  final List<SharedContactValue> addresses;

  /// Parses every `BEGIN:VCARD … END:VCARD` block in [text] (vCard 2.1, 3.0
  /// and 4.0). Unknown properties are ignored; malformed input yields as many
  /// contacts as could be read, never an exception.
  static List<SharedContact> parseVCards(String text) {
    final contacts = <SharedContact>[];
    List<_Property>? card;
    for (final line in _unfold(text)) {
      final property = _Property.tryParse(line);
      if (property == null) continue;
      if (property.name == 'BEGIN' && property.value.toUpperCase() == 'VCARD') {
        card = [];
      } else if (property.name == 'END' &&
          property.value.toUpperCase() == 'VCARD') {
        if (card != null) contacts.add(_build(card));
        card = null;
      } else {
        card?.add(property);
      }
    }
    return contacts;
  }

  static SharedContact _build(List<_Property> properties) {
    String? fn, given, family, org, title, note;
    final phones = <SharedContactValue>[];
    final emails = <SharedContactValue>[];
    final addresses = <SharedContactValue>[];

    for (final p in properties) {
      final parts = _splitStructured(p.value);
      switch (p.name) {
        case 'FN':
          fn ??= _blankToNull(_unescape(p.value));
        case 'N':
          // Family;Given;Additional;Prefix;Suffix
          family ??= parts.isNotEmpty ? _blankToNull(parts[0]) : null;
          given ??= parts.length > 1 ? _blankToNull(parts[1]) : null;
        case 'ORG':
          org ??= _blankToNull(
            parts.where((e) => e.trim().isNotEmpty).join(', '),
          );
        case 'TITLE':
          title ??= _blankToNull(_unescape(p.value));
        case 'NOTE':
          note ??= _blankToNull(_unescape(p.value));
        case 'TEL':
          final v = _blankToNull(
            _unescape(
              p.value,
            ).replaceFirst(RegExp(r'^tel:', caseSensitive: false), ''),
          );
          if (v != null) phones.add(SharedContactValue(v, label: p.label));
        case 'EMAIL':
          final v = _blankToNull(
            _unescape(
              p.value,
            ).replaceFirst(RegExp(r'^mailto:', caseSensitive: false), ''),
          );
          if (v != null) emails.add(SharedContactValue(v, label: p.label));
        case 'ADR':
          // PO box;Extended;Street;City;Region;Postal code;Country
          final line = parts.where((e) => e.trim().isNotEmpty).join(', ');
          if (line.isNotEmpty) {
            addresses.add(SharedContactValue(line, label: p.label));
          }
      }
    }

    fn ??= _blankToNull([given, family].whereType<String>().join(' '));
    return SharedContact(
      displayName: fn,
      givenName: given,
      familyName: family,
      organization: org,
      jobTitle: title,
      note: note,
      phones: phones,
      emails: emails,
      addresses: addresses,
    );
  }

  // Lines that start with a space or tab continue the previous one (RFC 6350).
  // vCard 2.1 quoted-printable values also continue after a trailing `=`.
  static Iterable<String> _unfold(String text) sync* {
    final buffer = StringBuffer();
    var hasContent = false;
    for (final raw in const LineSplitter().convert(text)) {
      if (hasContent && (raw.startsWith(' ') || raw.startsWith('\t'))) {
        buffer.write(raw.substring(1));
        continue;
      }
      if (hasContent &&
          buffer.toString().endsWith('=') &&
          _isQuotedPrintable(buffer.toString())) {
        final current = buffer.toString();
        buffer
          ..clear()
          ..write(current.substring(0, current.length - 1))
          ..write(raw);
        continue;
      }
      if (hasContent) yield buffer.toString();
      buffer
        ..clear()
        ..write(raw);
      hasContent = true;
    }
    if (hasContent) yield buffer.toString();
  }

  static bool _isQuotedPrintable(String line) {
    final colon = line.indexOf(':');
    return colon > 0 &&
        line.substring(0, colon).toUpperCase().contains('QUOTED-PRINTABLE');
  }

  static String? _blankToNull(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  // Splits on unescaped `;`, unescaping each part.
  static List<String> _splitStructured(String value) {
    final parts = <String>[];
    final current = StringBuffer();
    for (var i = 0; i < value.length; i++) {
      final c = value[i];
      if (c == r'\' && i + 1 < value.length) {
        current
          ..write(c)
          ..write(value[++i]);
      } else if (c == ';') {
        parts.add(_unescape(current.toString()));
        current.clear();
      } else {
        current.write(c);
      }
    }
    parts.add(_unescape(current.toString()));
    return parts;
  }

  static String _unescape(String s) {
    if (!s.contains(r'\')) return s;
    return s.replaceAllMapped(RegExp(r'\\(.)', dotAll: true), (m) {
      final c = m[1]!;
      return (c == 'n' || c == 'N') ? '\n' : c;
    });
  }

  @override
  String toString() =>
      'SharedContact($displayName, phones: $phones, emails: $emails)';
}

class _Property {
  _Property(this.name, this.params, this.value);

  final String name;
  final Map<String, List<String>> params;
  final String value;

  /// `work`, `home`, `cell`, ... from `TYPE=` (3.0 / 4.0) or bare parameters (2.1).
  String? get label {
    const ignored = {
      'pref',
      'voice',
      'internet',
      'quoted-printable',
      'utf-8',
      'charset=utf-8',
    };
    final types = <String>[
      ...?params['TYPE'],
      ...?params[''], // bare parameters such as `TEL;CELL:`
    ].map((e) => e.toLowerCase()).where((e) => !ignored.contains(e)).toList();
    return types.isEmpty ? null : types.join(', ');
  }

  static _Property? tryParse(String line) {
    final colon = _firstUnquoted(line, ':');
    if (colon <= 0) return null;
    final head = line.substring(0, colon).split(';');
    var name = head.first.toUpperCase();
    final dot = name.lastIndexOf('.'); // group prefix: item1.TEL
    if (dot >= 0) name = name.substring(dot + 1);

    final params = <String, List<String>>{};
    var quotedPrintable = false;
    for (final raw in head.skip(1)) {
      final eq = raw.indexOf('=');
      final key = eq < 0 ? '' : raw.substring(0, eq).toUpperCase();
      final values = (eq < 0 ? raw : raw.substring(eq + 1))
          .split(',')
          .map((e) => e.replaceAll('"', '').trim())
          .where((e) => e.isNotEmpty);
      params.putIfAbsent(key, () => []).addAll(values);
      if (key == 'ENCODING' &&
          values.any((e) => e.toUpperCase() == 'QUOTED-PRINTABLE')) {
        quotedPrintable = true;
      }
      if (key == '' && raw.toUpperCase() == 'QUOTED-PRINTABLE') {
        quotedPrintable = true;
      }
    }
    var value = line.substring(colon + 1);
    if (quotedPrintable) value = _decodeQuotedPrintable(value);
    return _Property(name, params, value);
  }

  static int _firstUnquoted(String s, String char) {
    var quoted = false;
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (c == '"') quoted = !quoted;
      if (c == char && !quoted) return i;
    }
    return -1;
  }

  static String _decodeQuotedPrintable(String s) {
    final bytes = <int>[];
    for (var i = 0; i < s.length; i++) {
      if (s[i] == '=' && i + 2 < s.length) {
        final byte = int.tryParse(s.substring(i + 1, i + 3), radix: 16);
        if (byte != null) {
          bytes.add(byte);
          i += 2;
          continue;
        }
      }
      bytes.addAll(utf8.encode(s[i]));
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}
