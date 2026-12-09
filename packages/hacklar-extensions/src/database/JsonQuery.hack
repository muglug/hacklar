namespace Hacklar;

use namespace HH\Lib\{Regex, Str};
case type JsonScalar = string | int | float | bool | null;

abstract final class JsonQuery {
    private static function path(vec<arraykey> $segments): \Hacklar\Sql {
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
        return \Hacklar\Sql::value($path);
    }

    private static function functionCall(
        \Hacklar\Sql $name,
        vec<\Hacklar\Sql> $arguments,
    ): \Hacklar\Sql {
        return $name->then(
            \Hacklar\Sql::join($arguments, \Hacklar\Sql::raw(', '))->parens(),
        );
    }

    private static function encoded(mixed $value): \Hacklar\Sql {
        $json = \json_encode($value, \JSON_PRESERVE_ZERO_FRACTION);
        invariant($json is string, 'Invalid JSON value');
        return \Hacklar\Sql::raw('CAST(')->then(\Hacklar\Sql::value($json))
            ->then(\Hacklar\Sql::raw(' AS JSON)'));
    }

    private static function pick(
        \Hacklar\Sql $document,
        \Hacklar\Sql $path,
    ): \Hacklar\Sql {
        return self::functionCall(
            \Hacklar\Sql::raw('JSON_EXTRACT'),
            vec[$document, $path],
        );
    }

    public static function scalar(
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
    ): \Hacklar\Sql {
        return self::pick($document, self::path($segments));
    }

    private static function type(
        Dialect $dialect,
        \Hacklar\Sql $document,
        \Hacklar\Sql $path,
    ): \Hacklar\Sql {
        return $dialect === \Hacklar\Dialect::MYSQL
            ? self::functionCall(
                \Hacklar\Sql::raw('LOWER'),
                vec[
                    self::functionCall(
                        \Hacklar\Sql::raw('JSON_TYPE'),
                        vec[self::pick($document, $path)],
                    ),
                ],
            )
            : self::functionCall(
                \Hacklar\Sql::raw('JSON_TYPE'),
                vec[$document, $path],
            );
    }

    private static function sqliteEquals(
        \Hacklar\Sql $type,
        Sql $value,
        \Hacklar\JsonScalar $wanted,
    ): \Hacklar\Sql {
        if ($wanted is null || $wanted is bool) {
            $label = $wanted is null ? 'null' : ($wanted ? 'true' : 'false');
            return $type->then(\Hacklar\Sql::raw(' = '))
                ->then(\Hacklar\Sql::value($label));
        }
        if ($wanted is string) {
            return \Hacklar\Sql::allOf(vec[
                $type->then(\Hacklar\Sql::raw(' = '))
                    ->then(\Hacklar\Sql::value('text')),
                $value->then(\Hacklar\Sql::raw(' COLLATE BINARY = '))
                    ->then(\Hacklar\Sql::value($wanted)),
            ]);
        }
        invariant(
            $wanted is int || \is_finite($wanted),
            'Expected a finite JSON number',
        );
        return \Hacklar\Sql::allOf(vec[
            $type->then(\Hacklar\Sql::raw(' IN '))
                ->then(
                    \Hacklar\Sql::join(
                        vec[
                            \Hacklar\Sql::value('integer'),
                            \Hacklar\Sql::value('real'),
                        ],
                        \Hacklar\Sql::raw(', '),
                    )->parens(),
                ),
            $value->then(\Hacklar\Sql::raw(' = '))
                ->then(\Hacklar\Sql::value($wanted)),
        ]);
    }

    public static function eq(
        \Hacklar\Dialect $dialect,
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
        \Hacklar\JsonScalar $expected,
    ): \Hacklar\Sql {
        $path = self::path($segments);
        $value = self::pick($document, $path);
        if ($dialect === \Hacklar\Dialect::MYSQL)
            return $value->then(\Hacklar\Sql::raw(' = '))
                ->then(self::encoded($expected));
        return self::sqliteEquals(
            self::type($dialect, $document, $path),
            $value,
            $expected,
        );
    }

    public static function hasKey(
        \Hacklar\Dialect $dialect,
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
        bool $present,
    ): \Hacklar\Sql {
        return self::type($dialect, $document, self::path($segments))->then(
            $present
                ? \Hacklar\Sql::raw(' IS NOT NULL')
                : \Hacklar\Sql::raw(' IS NULL'),
        );
    }

    public static function contains(
        \Hacklar\Dialect $dialect,
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
        vec<\Hacklar\JsonScalar> $values,
        bool $present,
    ): \Hacklar\Sql {
        $path = self::path($segments);
        $array = self::type($dialect, $document, $path)
            ->then(\Hacklar\Sql::raw(' = '))
            ->then(\Hacklar\Sql::value('array'));
        if ($dialect === \Hacklar\Dialect::MYSQL) {
            $checks = vec[$array, self::functionCall(
                \Hacklar\Sql::raw('JSON_CONTAINS'),
                vec[self::pick($document, $path), self::encoded($values)],
            )];
        } else {
            $checks = vec[$array];
            foreach ($values as $value) {
                $members = self::functionCall(
                    \Hacklar\Sql::raw('json_each'),
                    vec[$document, $path],
                );
                $match = self::sqliteEquals(
                    \Hacklar\Sql::column('lara_member', 'type'),
                    \Hacklar\Sql::column('lara_member', 'value'),
                    $value,
                );
                $checks[] = \Hacklar\Sql::raw('EXISTS (SELECT 1 FROM ')
                    ->then($members)
                    ->then(\Hacklar\Sql::raw(' AS lara_member WHERE '))
                    ->then($match)
                    ->then(\Hacklar\Sql::raw(')'));
            }
        }
        $matches = \Hacklar\Sql::allOf($checks);
        return $present
            ? $matches
            : \Hacklar\Sql::raw('NOT COALESCE(')->then($matches)
                ->then(\Hacklar\Sql::raw(', 0)'));
    }

    // Whether the array at the path shares any element with $values.
    public static function overlaps(
        \Hacklar\Dialect $dialect,
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
        vec<\Hacklar\JsonScalar> $values,
        bool $present,
    ): \Hacklar\Sql {
        if (\HH\Lib\C\is_empty($values)) {
            return $present
                ? \Hacklar\Sql::raw('1 = 0')
                : \Hacklar\Sql::raw('1 = 1');
        }
        $path = self::path($segments);
        $array = self::type($dialect, $document, $path)
            ->then(\Hacklar\Sql::raw(' = '))
            ->then(\Hacklar\Sql::value('array'));
        if ($dialect === \Hacklar\Dialect::MYSQL) {
            $shared = self::functionCall(
                \Hacklar\Sql::raw('JSON_OVERLAPS'),
                vec[self::pick($document, $path), self::encoded($values)],
            );
        } else {
            $members = self::functionCall(
                \Hacklar\Sql::raw('json_each'),
                vec[$document, $path],
            );
            $matches = vec[];
            foreach ($values as $value) {
                $matches[] = self::sqliteEquals(
                    \Hacklar\Sql::column('lara_member', 'type'),
                    \Hacklar\Sql::column('lara_member', 'value'),
                    $value,
                );
            }
            $shared = \Hacklar\Sql::raw('EXISTS (SELECT 1 FROM ')
                ->then($members)
                ->then(\Hacklar\Sql::raw(' AS lara_member WHERE '))
                ->then(\Hacklar\Sql::anyOf($matches))
                ->then(\Hacklar\Sql::raw(')'));
        }
        $overlap = \Hacklar\Sql::allOf(vec[$array, $shared]);
        return $present
            ? $overlap
            : \Hacklar\Sql::raw('NOT COALESCE(')->then($overlap)
                ->then(\Hacklar\Sql::raw(', 0)'));
    }

    public static function length(
        \Hacklar\Dialect $dialect,
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
        \Hacklar\Comparison $comparison,
        int $length,
    ): \Hacklar\Sql {
        invariant($length >= 0, 'Expected a nonnegative JSON array length');
        $path = self::path($segments);
        $size = self::functionCall(
            $dialect === \Hacklar\Dialect::MYSQL
                ? \Hacklar\Sql::raw('JSON_LENGTH')
                : \Hacklar\Sql::raw('JSON_ARRAY_LENGTH'),
            vec[$document, $path],
        );
        return \Hacklar\Sql::allOf(vec[
            self::type($dialect, $document, $path)
                ->then(\Hacklar\Sql::raw(' = '))
                ->then(\Hacklar\Sql::value('array')),
            $size->then(self::operator($comparison))
                ->then(\Hacklar\Sql::value($length)),
        ]);
    }

    private static function operator(\Hacklar\Comparison $comparison): Sql {
        switch ($comparison) {
            case \Hacklar\Comparison::EQ:
                return \Hacklar\Sql::raw(' = ');
            case \Hacklar\Comparison::NE:
                return \Hacklar\Sql::raw(' <> ');
            case \Hacklar\Comparison::GT:
                return \Hacklar\Sql::raw(' > ');
            case \Hacklar\Comparison::LT:
                return \Hacklar\Sql::raw(' < ');
            case \Hacklar\Comparison::GTE:
                return \Hacklar\Sql::raw(' >= ');
            case \Hacklar\Comparison::LTE:
                return \Hacklar\Sql::raw(' <= ');
        }
    }

    // The value at the path compared with $value, as Laravel compiles
    // where('column->path', $operator, $value). MySQL compares JSON values;
    // SQLite compares a number with a JSON number and a string with a JSON
    // string, and null and booleans only for (in)equality.
    public static function compare(
        \Hacklar\Dialect $dialect,
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
        \Hacklar\Comparison $comparison,
        \Hacklar\JsonScalar $value,
    ): \Hacklar\Sql {
        $path = self::path($segments);
        $extracted = self::pick($document, $path);
        if ($dialect === \Hacklar\Dialect::MYSQL)
            return $extracted->then(self::operator($comparison))
                ->then(self::encoded($value));
        if ($comparison === \Hacklar\Comparison::EQ)
            return self::eq($dialect, $document, $segments, $value);
        if ($comparison === \Hacklar\Comparison::NE)
            return \Hacklar\Sql::raw('NOT COALESCE(')
                ->then(self::eq($dialect, $document, $segments, $value))
                ->then(\Hacklar\Sql::raw(', 0)'));
        invariant(
            $value is int || $value is float || $value is string,
            'Only numbers and strings are ordered',
        );
        $type = self::type($dialect, $document, $path);
        $kind = $value is string
            ? $type->then(\Hacklar\Sql::raw(' = '))
                ->then(\Hacklar\Sql::value('text'))
            : $type->then(\Hacklar\Sql::raw(' IN '))
                ->then(
                    \Hacklar\Sql::join(
                        vec[
                            \Hacklar\Sql::value('integer'),
                            \Hacklar\Sql::value('real'),
                        ],
                        \Hacklar\Sql::raw(', '),
                    )->parens(),
                );
        return \Hacklar\Sql::allOf(vec[
            $kind,
            $extracted->then(self::operator($comparison))
                ->then(\Hacklar\Sql::value($value)),
        ]);
    }

    // Whether the path is missing or holds JSON null, as Laravel compiles
    // whereNull('column->path'); $null false negates it.
    public static function isNull(
        \Hacklar\Dialect $dialect,
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
        bool $null,
    ): \Hacklar\Sql {
        $path = self::path($segments);
        if ($dialect === \Hacklar\Dialect::MYSQL) {
            // Laravel compares with json_type('null') so the comparison holds
            // under any connection collation.
            $value = self::pick($document, $path);
            $type =
                self::functionCall(\Hacklar\Sql::raw('JSON_TYPE'), vec[$value]);
            $nullType = self::functionCall(
                \Hacklar\Sql::raw('JSON_TYPE'),
                vec[\Hacklar\Sql::value('null')],
            );
            return $null
                ? \Hacklar\Sql::anyOf(vec[
                    $value->then(\Hacklar\Sql::raw(' IS NULL')),
                    $type->then(\Hacklar\Sql::raw(' = '))->then($nullType),
                ])->parens()
                : \Hacklar\Sql::allOf(vec[
                    $value->then(\Hacklar\Sql::raw(' IS NOT NULL')),
                    $type->then(\Hacklar\Sql::raw(' != '))->then($nullType),
                ]);
        }
        $type = self::type($dialect, $document, $path);
        return $null
            ? \Hacklar\Sql::anyOf(vec[
                $type->then(\Hacklar\Sql::raw(' IS NULL')),
                $type->then(\Hacklar\Sql::raw(' = '))
                    ->then(\Hacklar\Sql::value('null')),
            ])->parens()
            : \Hacklar\Sql::allOf(vec[
                $type->then(\Hacklar\Sql::raw(' IS NOT NULL')),
                $type->then(\Hacklar\Sql::raw(' <> '))
                    ->then(\Hacklar\Sql::value('null')),
            ]);
    }

    // The document with $value set at the path, as Laravel compiles an
    // update of "column->path".
    public static function set(
        \Hacklar\Dialect $dialect,
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
        \Hacklar\JsonScalar $value,
    ): \Hacklar\Sql {
        $json = \json_encode($value, \JSON_PRESERVE_ZERO_FRACTION);
        invariant($json is string, 'Invalid JSON value');
        $encoded = $dialect === \Hacklar\Dialect::MYSQL
            ? self::encoded($value)
            : self::functionCall(
                \Hacklar\Sql::raw('json'),
                vec[\Hacklar\Sql::value($json)],
            );
        return self::functionCall(
            \Hacklar\Sql::raw('JSON_SET'),
            vec[$document, self::path($segments), $encoded],
        );
    }

    public static function projection(
        \Hacklar\Dialect $dialect,
        \Hacklar\Sql $document,
        vec<arraykey> $segments,
    ): \Hacklar\Sql {
        $path = self::path($segments);
        $value = self::pick($document, $path);
        if ($dialect === \Hacklar\Dialect::MYSQL)
            return \Hacklar\Sql::raw('CAST(')->then($value)
                ->then(\Hacklar\Sql::raw(' AS CHAR CHARACTER SET utf8mb4)'));
        return \Hacklar\Sql::raw('CASE ')
            ->then(self::type($dialect, $document, $path))
            ->then(\Hacklar\Sql::raw(' WHEN '))
            ->then(\Hacklar\Sql::value('true'))
            ->then(\Hacklar\Sql::raw(' THEN '))
            ->then(\Hacklar\Sql::value('true'))
            ->then(\Hacklar\Sql::raw(' WHEN '))
            ->then(\Hacklar\Sql::value('false'))
            ->then(\Hacklar\Sql::raw(' THEN '))
            ->then(\Hacklar\Sql::value('false'))
            ->then(\Hacklar\Sql::raw(' ELSE '))
            ->then(
                self::functionCall(
                    \Hacklar\Sql::raw('JSON_QUOTE'),
                    vec[$value],
                ),
            )
            ->then(\Hacklar\Sql::raw(' END'));
    }
}
