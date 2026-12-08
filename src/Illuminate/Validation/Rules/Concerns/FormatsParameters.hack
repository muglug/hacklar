namespace Illuminate\Validation\Rules\Concerns;

use namespace HH\Lib\{C, Str, Vec};

// Laravel's Illuminate\Validation\Rules\Concerns\FormatsParameters: the
// rule string of a ParameterizedRule, quoting parameters that hold commas
// or double quotes.
trait FormatsParameters {
    abstract public function toArray(): vec<string>;

    // Convert the rule to a validation string.
    public function __toString(): string {
        $parameters = $this->toArray();
        $rule = $parameters[0];
        $parameters = Vec\drop($parameters, 1);

        return $rule.
            (
                C\is_empty($parameters)
                    ? ''
                    : ':'.$this->formatParameters($parameters)
            );
    }

    // Format the rule parameters.
    protected function formatParameters(vec<string> $parameters): string {
        return Str\join(
            Vec\map(
                $parameters,
                $parameter ==> Str\contains($parameter, ',') ||
                    Str\contains($parameter, '"')
                    ? '"'.Str\replace($parameter, '"', '""').'"'
                    : $parameter,
            ),
            ',',
        );
    }
}
