namespace Illuminate\Routing;

use namespace HH\Lib\{C, Regex, Vec};

case type RouteConstraintParameters = string | vec<string>;
type ResourceConstraints = dict<string, (function(string): bool)>;

trait CreatesRegularExpressionRouteConstraints {
    abstract public function where(ResourceConstraints $wheres): this;

    public function whereAlpha(RouteConstraintParameters $parameters): this {
        return $this->assignExpressionToParameters(
            $parameters,
            $value ==> Regex\matches($value, re'/^[a-zA-Z]+$/D'),
        );
    }

    public function whereAlphaNumeric(
        RouteConstraintParameters $parameters,
    ): this {
        return $this->assignExpressionToParameters(
            $parameters,
            $value ==> Regex\matches($value, re'/^[a-zA-Z0-9]+$/D'),
        );
    }

    public function whereNumber(RouteConstraintParameters $parameters): this {
        return $this->assignExpressionToParameters(
            $parameters,
            $value ==> Regex\matches($value, re'/^[0-9]+$/D'),
        );
    }

    public function whereUlid(RouteConstraintParameters $parameters): this {
        return $this->assignExpressionToParameters(
            $parameters,
            $value ==> Regex\matches(
                $value,
                re'/^[0-7][0-9a-hjkmnp-tv-zA-HJKMNP-TV-Z]{25}$/D',
            ),
        );
    }

    public function whereUuid(RouteConstraintParameters $parameters): this {
        return $this->assignExpressionToParameters(
            $parameters,
            $value ==> Regex\matches(
                $value,
                re'/^[\da-fA-F]{8}-[\da-fA-F]{4}-[\da-fA-F]{4}-[\da-fA-F]{4}-[\da-fA-F]{12}$/D',
            ),
        );
    }

    public function whereIn(
        RouteConstraintParameters $parameters,
        vec<arraykey> $values,
    ): this {
        $allowed = keyset(Vec\map($values, $value ==> (string)$value));
        return $this->assignExpressionToParameters(
            $parameters,
            $value ==> C\contains($allowed, $value),
        );
    }

    protected function assignExpressionToParameters(
        RouteConstraintParameters $parameters,
        (function(string): bool) $allows,
    ): this {
        $wheres = dict[];
        foreach (
            $parameters is string ? vec[$parameters] : $parameters as $parameter
        )
            $wheres[$parameter] = $allows;
        return $this->where($wheres);
    }
}
