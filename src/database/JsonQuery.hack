namespace Lara;

use namespace HH\Lib\{Regex, Str};

case type JsonScalar = string | int | float | bool | null;

abstract final class JsonQuery {
  private static function path(vec<arraykey> $segments): Sql {
    $path = '$';
    foreach ($segments as $segment) {
      if ($segment is int) {
        invariant($segment >= 0, 'A JSON array index must be nonnegative');
        $path .= '['.(string)$segment.']';
      } else {
        invariant(
          $segment !== '' &&
            !Str\contains($segment, '"') &&
            !Str\contains($segment, '\\') &&
            !Regex\matches($segment, re'/[\x00-\x1f]/'),
          'Invalid JSON property name',
        );
        $path .= '."'.$segment.'"';
      }
    }
    return Sql::value($path);
  }

  private static function functionCall(Sql $name, vec<Sql> $arguments): Sql {
    return $name->then(Sql::join($arguments, Sql::raw(', '))->parens());
  }

  private static function encoded(mixed $value): Sql {
    $json = \json_encode($value, \JSON_PRESERVE_ZERO_FRACTION);
    invariant($json is string, 'Invalid JSON value');
    return
      Sql::raw('CAST(')->then(Sql::value($json))->then(Sql::raw(' AS JSON)'));
  }

  private static function pick(Sql $document, Sql $path): Sql {
    return self::functionCall(Sql::raw('JSON_EXTRACT'), vec[$document, $path]);
  }

  public static function scalar(Sql $document, vec<arraykey> $segments): Sql {
    return self::pick($document, self::path($segments));
  }

  private static function type(
    Dialect $dialect,
    Sql $document,
    Sql $path,
  ): Sql {
    return $dialect === Dialect::MYSQL
      ? self::functionCall(
          Sql::raw('LOWER'),
          vec[
            self::functionCall(
              Sql::raw('JSON_TYPE'),
              vec[self::pick($document, $path)],
            ),
          ],
        )
      : self::functionCall(Sql::raw('JSON_TYPE'), vec[$document, $path]);
  }

  private static function sqliteEquals(
    Sql $type,
    Sql $value,
    JsonScalar $wanted,
  ): Sql {
    if ($wanted is null || $wanted is bool) {
      $label = $wanted is null ? 'null' : ($wanted ? 'true' : 'false');
      return $type->then(Sql::raw(' = '))->then(Sql::value($label));
    }
    if ($wanted is string) {
      return Sql::allOf(vec[
        $type->then(Sql::raw(' = '))->then(Sql::value('text')),
        $value->then(Sql::raw(' COLLATE BINARY = '))->then(Sql::value($wanted)),
      ]);
    }
    invariant(
      $wanted is int || \is_finite($wanted),
      'Expected a finite JSON number',
    );
    return Sql::allOf(vec[
      $type->then(Sql::raw(' IN '))
        ->then(
          Sql::join(
            vec[Sql::value('integer'), Sql::value('real')],
            Sql::raw(', '),
          )->parens(),
        ),
      $value->then(Sql::raw(' = '))->then(Sql::value($wanted)),
    ]);
  }

  public static function eq(
    Dialect $dialect,
    Sql $document,
    vec<arraykey> $segments,
    JsonScalar $expected,
  ): Sql {
    $path = self::path($segments);
    $value = self::pick($document, $path);
    if ($dialect === Dialect::MYSQL)
      return $value->then(Sql::raw(' = '))->then(self::encoded($expected));
    return self::sqliteEquals(
      self::type($dialect, $document, $path),
      $value,
      $expected,
    );
  }

  public static function hasKey(
    Dialect $dialect,
    Sql $document,
    vec<arraykey> $segments,
    bool $present,
  ): Sql {
    return self::type($dialect, $document, self::path($segments))->then(
      $present ? Sql::raw(' IS NOT NULL') : Sql::raw(' IS NULL'),
    );
  }

  public static function contains(
    Dialect $dialect,
    Sql $document,
    vec<arraykey> $segments,
    vec<JsonScalar> $values,
    bool $present,
  ): Sql {
    $path = self::path($segments);
    $array = self::type($dialect, $document, $path)->then(Sql::raw(' = '))
      ->then(Sql::value('array'));
    if ($dialect === Dialect::MYSQL) {
      $checks = vec[$array, self::functionCall(
        Sql::raw('JSON_CONTAINS'),
        vec[self::pick($document, $path), self::encoded($values)],
      )];
    } else {
      $checks = vec[$array];
      foreach ($values as $value) {
        $members =
          self::functionCall(Sql::raw('json_each'), vec[$document, $path]);
        $match = self::sqliteEquals(
          SelectQuery::column('lara_member', 'type'),
          SelectQuery::column('lara_member', 'value'),
          $value,
        );
        $checks[] = Sql::raw('EXISTS (SELECT 1 FROM ')->then($members)
          ->then(Sql::raw(' AS lara_member WHERE '))
          ->then($match)
          ->then(Sql::raw(')'));
      }
    }
    $matches = Sql::allOf($checks);
    return $present
      ? $matches
      : Sql::raw('NOT COALESCE(')->then($matches)->then(Sql::raw(', 0)'));
  }

  public static function length(
    Dialect $dialect,
    Sql $document,
    vec<arraykey> $segments,
    Comparison $comparison,
    int $length,
  ): Sql {
    invariant($length >= 0, 'Expected a nonnegative JSON array length');
    $path = self::path($segments);
    $size = self::functionCall(
      $dialect === Dialect::MYSQL
        ? Sql::raw('JSON_LENGTH')
        : Sql::raw('JSON_ARRAY_LENGTH'),
      vec[$document, $path],
    );
    $operators = dict[
      Comparison::EQ => Sql::raw(' = '),
      Comparison::NE => Sql::raw(' <> '),
      Comparison::GT => Sql::raw(' > '),
      Comparison::LT => Sql::raw(' < '),
    ];
    return Sql::allOf(vec[
      self::type($dialect, $document, $path)->then(Sql::raw(' = '))
        ->then(Sql::value('array')),
      $size->then($operators[$comparison])->then(Sql::value($length)),
    ]);
  }

  public static function projection(
    Dialect $dialect,
    Sql $document,
    vec<arraykey> $segments,
  ): Sql {
    $path = self::path($segments);
    $value = self::pick($document, $path);
    if ($dialect === Dialect::MYSQL)
      return Sql::raw('CAST(')->then($value)
        ->then(Sql::raw(' AS CHAR CHARACTER SET utf8mb4)'));
    return Sql::raw('CASE ')->then(self::type($dialect, $document, $path))
      ->then(Sql::raw(' WHEN '))
      ->then(Sql::value('true'))
      ->then(Sql::raw(' THEN '))
      ->then(Sql::value('true'))
      ->then(Sql::raw(' WHEN '))
      ->then(Sql::value('false'))
      ->then(Sql::raw(' THEN '))
      ->then(Sql::value('false'))
      ->then(Sql::raw(' ELSE '))
      ->then(self::functionCall(Sql::raw('JSON_QUOTE'), vec[$value]))
      ->then(Sql::raw(' END'));
  }
}
