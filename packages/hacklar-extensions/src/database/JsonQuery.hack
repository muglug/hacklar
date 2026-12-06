namespace Lara;

use namespace HH\Lib\{Regex, Str};
case type JsonScalar = string | int | float | bool | null;

abstract final class JsonQuery {
    private static function path(vec<arraykey> $segments): \Lara\Sql {
        $path = '$';
        foreach ($segments as $segment) {
            if ($segment is int) {
                invariant(
                    $segment >= 0,
                    'A JSON array index must be nonnegative',
                );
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
        return \Lara\Sql::value($path);
    }

    private static function functionCall(
        \Lara\Sql $name,
        vec<\Lara\Sql> $arguments,
    ): \Lara\Sql {
        return $name->then(
            \Lara\Sql::join($arguments, \Lara\Sql::raw(', '))->parens(),
        );
    }

    private static function encoded(mixed $value): \Lara\Sql {
        $json = \json_encode($value, \JSON_PRESERVE_ZERO_FRACTION);
        invariant($json is string, 'Invalid JSON value');
        return \Lara\Sql::raw('CAST(')->then(\Lara\Sql::value($json))
            ->then(\Lara\Sql::raw(' AS JSON)'));
    }

    private static function pick(
        \Lara\Sql $document,
        \Lara\Sql $path,
    ): \Lara\Sql {
        return self::functionCall(
            \Lara\Sql::raw('JSON_EXTRACT'),
            vec[$document, $path],
        );
    }

    public static function scalar(
        \Lara\Sql $document,
        vec<arraykey> $segments,
    ): \Lara\Sql {
        return self::pick($document, self::path($segments));
    }

    private static function type(
        Dialect $dialect,
        \Lara\Sql $document,
        \Lara\Sql $path,
    ): \Lara\Sql {
        return $dialect === \Lara\Dialect::MYSQL
            ? self::functionCall(
                \Lara\Sql::raw('LOWER'),
                vec[
                    self::functionCall(
                        \Lara\Sql::raw('JSON_TYPE'),
                        vec[self::pick($document, $path)],
                    ),
                ],
            )
            : self::functionCall(
                \Lara\Sql::raw('JSON_TYPE'),
                vec[$document, $path],
            );
    }

    private static function sqliteEquals(
        \Lara\Sql $type,
        Sql $value,
        \Lara\JsonScalar $wanted,
    ): \Lara\Sql {
        if ($wanted is null || $wanted is bool) {
            $label = $wanted is null ? 'null' : ($wanted ? 'true' : 'false');
            return $type->then(\Lara\Sql::raw(' = '))
                ->then(\Lara\Sql::value($label));
        }
        if ($wanted is string) {
            return \Lara\Sql::allOf(vec[
                $type->then(\Lara\Sql::raw(' = '))
                    ->then(\Lara\Sql::value('text')),
                $value->then(\Lara\Sql::raw(' COLLATE BINARY = '))
                    ->then(\Lara\Sql::value($wanted)),
            ]);
        }
        invariant(
            $wanted is int || \is_finite($wanted),
            'Expected a finite JSON number',
        );
        return \Lara\Sql::allOf(vec[
            $type->then(\Lara\Sql::raw(' IN '))
                ->then(
                    \Lara\Sql::join(
                        vec[
                            \Lara\Sql::value('integer'),
                            \Lara\Sql::value('real'),
                        ],
                        \Lara\Sql::raw(', '),
                    )->parens(),
                ),
            $value->then(\Lara\Sql::raw(' = '))
                ->then(\Lara\Sql::value($wanted)),
        ]);
    }

    public static function eq(
        \Lara\Dialect $dialect,
        \Lara\Sql $document,
        vec<arraykey> $segments,
        \Lara\JsonScalar $expected,
    ): \Lara\Sql {
        $path = self::path($segments);
        $value = self::pick($document, $path);
        if ($dialect === \Lara\Dialect::MYSQL)
            return $value->then(\Lara\Sql::raw(' = '))
                ->then(self::encoded($expected));
        return self::sqliteEquals(
            self::type($dialect, $document, $path),
            $value,
            $expected,
        );
    }

    public static function hasKey(
        \Lara\Dialect $dialect,
        \Lara\Sql $document,
        vec<arraykey> $segments,
        bool $present,
    ): \Lara\Sql {
        return self::type($dialect, $document, self::path($segments))->then(
            $present
                ? \Lara\Sql::raw(' IS NOT NULL')
                : \Lara\Sql::raw(' IS NULL'),
        );
    }

    public static function contains(
        \Lara\Dialect $dialect,
        \Lara\Sql $document,
        vec<arraykey> $segments,
        vec<\Lara\JsonScalar> $values,
        bool $present,
    ): \Lara\Sql {
        $path = self::path($segments);
        $array = self::type($dialect, $document, $path)
            ->then(\Lara\Sql::raw(' = '))
            ->then(\Lara\Sql::value('array'));
        if ($dialect === \Lara\Dialect::MYSQL) {
            $checks = vec[$array, self::functionCall(
                \Lara\Sql::raw('JSON_CONTAINS'),
                vec[self::pick($document, $path), self::encoded($values)],
            )];
        } else {
            $checks = vec[$array];
            foreach ($values as $value) {
                $members = self::functionCall(
                    \Lara\Sql::raw('json_each'),
                    vec[$document, $path],
                );
                $match = self::sqliteEquals(
                    \Illuminate\Database\Query\Builder::column(
                        'lara_member',
                        'type',
                    ),
                    \Illuminate\Database\Query\Builder::column(
                        'lara_member',
                        'value',
                    ),
                    $value,
                );
                $checks[] = \Lara\Sql::raw('EXISTS (SELECT 1 FROM ')
                    ->then($members)
                    ->then(\Lara\Sql::raw(' AS lara_member WHERE '))
                    ->then($match)
                    ->then(\Lara\Sql::raw(')'));
            }
        }
        $matches = \Lara\Sql::allOf($checks);
        return $present
            ? $matches
            : \Lara\Sql::raw('NOT COALESCE(')->then($matches)
                ->then(\Lara\Sql::raw(', 0)'));
    }

    public static function length(
        \Lara\Dialect $dialect,
        \Lara\Sql $document,
        vec<arraykey> $segments,
        \Lara\Comparison $comparison,
        int $length,
    ): \Lara\Sql {
        invariant($length >= 0, 'Expected a nonnegative JSON array length');
        $path = self::path($segments);
        $size = self::functionCall(
            $dialect === \Lara\Dialect::MYSQL
                ? \Lara\Sql::raw('JSON_LENGTH')
                : \Lara\Sql::raw('JSON_ARRAY_LENGTH'),
            vec[$document, $path],
        );
        $operators = dict[
            \Lara\Comparison::EQ => \Lara\Sql::raw(' = '),
            \Lara\Comparison::NE => \Lara\Sql::raw(' <> '),
            \Lara\Comparison::GT => \Lara\Sql::raw(' > '),
            \Lara\Comparison::LT => \Lara\Sql::raw(' < '),
        ];
        return \Lara\Sql::allOf(vec[
            self::type($dialect, $document, $path)->then(\Lara\Sql::raw(' = '))
                ->then(\Lara\Sql::value('array')),
            $size->then($operators[$comparison])
                ->then(\Lara\Sql::value($length)),
        ]);
    }

    public static function projection(
        \Lara\Dialect $dialect,
        \Lara\Sql $document,
        vec<arraykey> $segments,
    ): \Lara\Sql {
        $path = self::path($segments);
        $value = self::pick($document, $path);
        if ($dialect === \Lara\Dialect::MYSQL)
            return \Lara\Sql::raw('CAST(')->then($value)
                ->then(\Lara\Sql::raw(' AS CHAR CHARACTER SET utf8mb4)'));
        return \Lara\Sql::raw('CASE ')
            ->then(self::type($dialect, $document, $path))
            ->then(\Lara\Sql::raw(' WHEN '))
            ->then(\Lara\Sql::value('true'))
            ->then(\Lara\Sql::raw(' THEN '))
            ->then(\Lara\Sql::value('true'))
            ->then(\Lara\Sql::raw(' WHEN '))
            ->then(\Lara\Sql::value('false'))
            ->then(\Lara\Sql::raw(' THEN '))
            ->then(\Lara\Sql::value('false'))
            ->then(\Lara\Sql::raw(' ELSE '))
            ->then(
                self::functionCall(\Lara\Sql::raw('JSON_QUOTE'), vec[$value]),
            )
            ->then(\Lara\Sql::raw(' END'));
    }
}
