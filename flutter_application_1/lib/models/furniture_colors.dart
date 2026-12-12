/// Groups catalog color descriptions into the palette used by the filter.
Set<String> furnitureColorGroups(String description) {
  final groups = <String>{};
  for (final rawPart in description.split(',')) {
    final part = rawPart
        .replaceAll(RegExp(r'\([^)]*\)'), '')
        .trim()
        .toLowerCase();
    if (part.isEmpty || part == 'тодорхойгүй') continue;
    final before = groups.length;
    final brown =
        part.contains('бор') ||
        part.contains('хүрэн') ||
        part.contains('модон') ||
        part.contains('карамель');
    final pink = part.contains('ягаан');
    if (brown) groups.add('Бор / хүрэн');
    if (part.contains('саарал')) groups.add('Саарал');
    if (part.contains('хар') &&
        !part.contains('хар хүрэн') &&
        !part.contains('хар бор')) {
      groups.add('Хар');
    }
    if (pink) groups.add('Ягаан');
    if (part.contains('цагаан') ||
        part.contains('цөцгий') ||
        part.contains('беж') ||
        part.contains('зааны ясан') ||
        (part.contains('цайвар') && !pink)) {
      groups.add('Цагаан / цөцгий');
    }
    if (part.contains('ногоон')) groups.add('Ногоон');
    if (RegExp(r'(^|[\s/])улаан($|[\s/])').hasMatch(part)) groups.add('Улаан');
    if (part.contains('алтлаг')) groups.add('Алтлаг');
    if (groups.length == before &&
        !groups.any((group) => group.toLowerCase() == part)) {
      // Keep unrecognized descriptions available instead of hiding products.
      final recognized =
          brown ||
          pink ||
          part.contains('саарал') ||
          part.contains('хар') ||
          part.contains('цагаан') ||
          part.contains('цөцгий') ||
          part.contains('беж') ||
          part.contains('зааны ясан') ||
          part.contains('цайвар') ||
          part.contains('ногоон') ||
          RegExp(r'(^|[\s/])улаан($|[\s/])').hasMatch(part) ||
          part.contains('алтлаг');
      if (!recognized) groups.add(rawPart.trim());
    }
  }
  return groups;
}
