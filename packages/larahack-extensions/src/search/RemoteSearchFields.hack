namespace Lara;

use namespace HH\Lib\{C, Regex, Str, Vec};
enum SearchAttributeType: string as string {
    TEXT = 'string';
    INTEGER = 'int';
    DECIMAL = 'float';
    BOOLEAN = 'bool';
}

type SearchAttribute = shape(
    'type' => \Lara\SearchAttributeType,
    ?'filterable' => bool,
    ?'sortable' => bool,
);

enum SearchOperator: string as string {
    EQ = '=';
    NE = '!=';
    LT = '<';
    LE = '<=';
    GT = '>';
    GE = '>=';
    IN = 'IN';
    NOT_IN = 'NOT IN';
}

type SearchFilter = shape(
    'field' => string,
    'operator' => \Lara\SearchOperator,
    'value' => mixed,
);

type SearchOrder = shape('field' => string, 'direction' => \Lara\Direction);

type SearchConstraints = shape(
    ?'filters' => vec<\Lara\SearchFilter>,
    ?'orders' => vec<\Lara\SearchOrder>,
);

final class RemoteSearchFields {
    public function __construct(
        private vec<string> $text,
        private dict<string, \Lara\SearchAttribute> $attributes,
        keyset<string> $reserved,
    ) {
        foreach ($attributes as $field => $definition) {
            invariant(
                ($field === 'id' || !C\contains($reserved, $field)) &&
                    Regex\matches($field, re'/^[A-Za-z_][A-Za-z_0-9]*$/D'),
                'Invalid search attribute %s',
                $field,
            );
            if ($field === 'id' || C\contains($text, $field))
                invariant(
                    $definition['type'] === \Lara\SearchAttributeType::TEXT,
                    'Search attribute %s must be text',
                    $field,
                );
        }
    }

    public function declared(): bool {
        return !C\is_empty($this->attributes);
    }

    public function document(dict<string, mixed> $values): dict<string, mixed> {
        $document = dict[];
        foreach ($this->attributes as $field => $definition) {
            if ($field === 'id' || C\contains($this->text, $field)) continue;
            $value = $values[$field] ?? null;
            $document[$field] = $value is null
                ? null
                : self::validate($field, $definition['type'], $value);
        }
        return $document;
    }

    public function meiliSettings(): dict<string, vec<string>> {
        if (!$this->declared()) return dict[];
        $filtered = vec[];
        $sorted = vec[];
        foreach ($this->attributes as $name => $definition) {
            if ($definition['filterable'] ?? false) $filtered[] = $name;
            if ($definition['sortable'] ?? false) $sorted[] = $name;
        }
        return dict[
            'filterableAttributes' => $filtered,
            'sortableAttributes' => $sorted,
        ];
    }

    public function typesenseFields(): dict<string, dict<string, mixed>> {
        $fields = dict[];
        foreach ($this->text as $name)
            $fields[$name] =
                dict['name' => $name, 'type' => 'string', 'optional' => true];
        foreach ($this->attributes as $name => $definition) {
            if ($name === 'id') continue;
            $type = $definition['type'] === \Lara\SearchAttributeType::INTEGER
                ? 'int64'
                : $definition['type'];
            $fields[$name] = dict[
                'name' => $name,
                'type' => $type,
                'optional' => true,
                'facet' => $definition['filterable'] ?? false,
                'sort' => $definition['sortable'] ?? false,
            ];
        }
        return $fields;
    }

    public function pufferSchema(): dict<string, dict<string, mixed>> {
        $schema = dict[];
        foreach ($this->text as $field)
            $schema[$field] = dict[
                'type' => 'string',
                'full_text_search' => true,
                'filterable' => (
                    $this->attributes[$field]['filterable'] ?? true
                ) ||
                    ($this->attributes[$field]['sortable'] ?? false),
            ];
        foreach ($this->attributes as $name => $definition) {
            if ($name === 'id' || isset($schema[$name])) continue;
            $schema[$name] = dict[
                'type' => $definition['type'],
                'filterable' => ($definition['filterable'] ?? false) ||
                    ($definition['sortable'] ?? false),
            ];
        }
        return $schema;
    }

    public function verifyTypesenseField(
        string $name,
        dict<arraykey, mixed> $actual,
        dict<string, mixed> $expected,
    ): void {
        if (!C\contains_key($this->attributes, $name)) return;
        invariant(
            ($actual['type'] ?? null) === ($expected['type'] ?? null) &&
                (
                    ($expected['facet'] ?? false) !== true ||
                    ($actual['facet'] ?? false) === true
                ) &&
                (
                    ($expected['sort'] ?? false) !== true ||
                    ($actual['sort'] ?? false) === true
                ),
            'Typesense attribute %s has different settings; rebuild the collection',
            $name,
        );
    }

    public function options(
        \Lara\SearchDriver $driver,
        string $terms,
        \Lara\SearchRanking $ranking,
        \Lara\SearchConstraints $constraints,
    ): ?dict<string, mixed> {
        $orders = $constraints['orders'] ?? vec[];
        $args = $this->orderOptions($driver, $terms, $ranking, $orders);
        $conditions = vec[];
        $noMatches = false;
        foreach ($constraints['filters'] ?? vec[] as $filter) {
            $field = $filter['field'];
            $definition = $this->attributes[$field] ??
                shape(
                    'type' => \Lara\SearchAttributeType::TEXT,
                    'filterable' => false,
                );
            invariant(
                ($definition['filterable'] ?? false) === true,
                'Search attribute %s is not filterable',
                $field,
            );
            $type = $definition['type'];
            $operator = $filter['operator'];
            $isMembership = $operator === \Lara\SearchOperator::IN ||
                $operator === \Lara\SearchOperator::NOT_IN;
            if ($isMembership) {
                $values = $filter['value'];
                invariant($values is vec<_>, 'Search membership needs a list');
                if (C\is_empty($values)) {
                    $noMatches =
                        $noMatches || $operator === \Lara\SearchOperator::IN;
                    continue;
                }
                $value = Vec\map(
                    $values,
                    $item ==> self::validate($field, $type, $item),
                );
            } else {
                invariant(
                    $operator === \Lara\SearchOperator::EQ ||
                        $operator === \Lara\SearchOperator::NE ||
                        $type === SearchAttributeType::INTEGER ||
                        $type === SearchAttributeType::DECIMAL,
                    'Range filters require a numeric search attribute',
                );
                $value = self::validate($field, $type, $filter['value']);
            }
            $conditions[] = self::filter($driver, $field, $operator, $value);
        }
        if ($noMatches) return null;
        if (C\is_empty($conditions)) return $args;
        switch ($driver) {
            case \Lara\SearchDriver::MEILI:
                $args['filter'] = Str\join(
                    Vec\map($conditions, $v ==> $v as string),
                    ' AND ',
                );
                break;
            case \Lara\SearchDriver::TYPESENSE:
                $args['filter_by'] =
                    Str\join(Vec\map($conditions, $v ==> $v as string), ' && ');
                break;
            case \Lara\SearchDriver::TURBOPUFFER:
                $args['filters'] = C\count($conditions) === 1
                    ? $conditions[0]
                    : vec['And', $conditions];
                break;
        }
        return $args;
    }

    private function orderOptions(
        \Lara\SearchDriver $driver,
        string $terms,
        \Lara\SearchRanking $ranking,
        vec<\Lara\SearchOrder> $orders,
    ): dict<string, mixed> {
        if (C\is_empty($orders)) return dict[];
        invariant(
            $ranking === \Lara\SearchRanking::TEXT,
            'Vector search uses relevance ordering',
        );
        if ($driver === \Lara\SearchDriver::TYPESENSE)
            invariant(
                C\count($orders) <= 3,
                'Typesense supports at most three sort fields',
            );
        if ($driver === \Lara\SearchDriver::TURBOPUFFER)
            invariant(
                C\count($orders) <= 8 && Str\trim($terms) === '',
                'Turbopuffer supports up to eight sort fields when search terms are empty',
            );
        $parts = vec[];
        foreach ($orders as $order) {
            $field = $order['field'];
            invariant(
                ($this->attributes[$field]['sortable'] ?? false) &&
                    (
                        $driver !== \Lara\SearchDriver::TYPESENSE ||
                        $field !== 'id'
                    ),
                'Search attribute %s is not sortable on this engine',
                $field,
            );
            $parts[] =
                tuple($field, Str\lowercase((string)$order['direction']));
        }
        $parameters = Vec\map($parts, $p ==> $p[0].':'.$p[1]);
        switch ($driver) {
            case \Lara\SearchDriver::MEILI:
                return dict['sort' => $parameters];
            case \Lara\SearchDriver::TYPESENSE:
                return dict['sort_by' => Str\join($parameters, ',')];
            case \Lara\SearchDriver::TURBOPUFFER:
                return dict['rank_by' => $parts];
        }
    }

    private static function validate(
        string $field,
        \Lara\SearchAttributeType $type,
        mixed $value,
    ): mixed {
        switch ($type) {
            case \Lara\SearchAttributeType::TEXT:
                $valid = $value is string;
                break;
            case \Lara\SearchAttributeType::INTEGER:
                $valid = $value is int;
                break;
            case \Lara\SearchAttributeType::DECIMAL:
                $valid = $value is num && \is_finite((float)$value);
                break;
            case \Lara\SearchAttributeType::BOOLEAN:
                $valid = $value is bool;
                break;
        }
        invariant($valid, 'Search attribute %s expects %s', $field, $type);
        return $value;
    }

    private static function filter(
        \Lara\SearchDriver $driver,
        string $field,
        \Lara\SearchOperator $operator,
        mixed $value,
    ): mixed {
        if ($driver === \Lara\SearchDriver::TURBOPUFFER) {
            $operators = dict[
                \Lara\SearchOperator::EQ => 'Eq',
                \Lara\SearchOperator::NE => 'NotEq',
                \Lara\SearchOperator::LT => 'Lt',
                \Lara\SearchOperator::LE => 'Lte',
                \Lara\SearchOperator::GT => 'Gt',
                \Lara\SearchOperator::GE => 'Gte',
                \Lara\SearchOperator::IN => 'In',
                \Lara\SearchOperator::NOT_IN => 'NotIn',
            ];
            return vec[$field, $operators[$operator], $value];
        }
        if ($value is vec<_>) {
            $parsed = Str\join(
                Vec\map($value, $v ==> self::literal($driver, $v)),
                ', ',
            );
            $op = $driver === \Lara\SearchDriver::MEILI
                ? ' '.$operator.' '
                : ($operator === \Lara\SearchOperator::IN ? ':=' : ':!=');
            return $field.$op.'['.$parsed.']';
        }
        $literal = self::literal($driver, $value);
        return $driver === \Lara\SearchDriver::TYPESENSE
            ? $field.':'.$operator.$literal
            : $field.' '.$operator.' '.$literal;
    }

    private static function literal(
        \Lara\SearchDriver $driver,
        mixed $value,
    ): string {
        if (!($value is string)) return \json_encode($value) as string;
        if ($driver === \Lara\SearchDriver::TYPESENSE) {
            invariant(
                !Str\contains($value, '`'),
                'Typesense cannot escape a backtick',
            );
            return '`'.$value.'`';
        }
        return '"'.
            Str\replace_every($value, dict['\\' => '\\\\', '"' => '\\"']).
            '"';
    }
}
