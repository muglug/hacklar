namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str};

type RouteDomainLabel = shape(
    'prefix' => string,
    'suffix' => string,
    ?'parameter' => string,
);

final class RouteDomain {
    private vec<RouteDomainLabel> $labels = vec[];
    private dict<string, ?string> $parameters = dict[];
    private string $pattern;

    public function __construct(string $pattern) {
        $normalized = vec[];
        foreach (Str\split($pattern, '.') as $label) {
            $match = Regex\first_match(
                $label,
                re'/^(?<prefix>[a-zA-Z0-9-]*)\{(?<name>[a-zA-Z_][a-zA-Z0-9_]*)(?::(?<field>[a-zA-Z_][a-zA-Z0-9_]*))?\}(?<suffix>[a-zA-Z0-9-]*)$/D',
            );
            if ($match is null) {
                $literal = Str\lowercase($label);
                invariant(self::validLabel($literal), 'Invalid route domain');
                $this->labels[] = shape('prefix' => $literal, 'suffix' => '');
                $normalized[] = $literal;
                continue;
            }
            $name = $match['name'];
            invariant(
                !C\contains_key($this->parameters, $name),
                'Duplicate route domain parameter %s',
                $name,
            );
            $prefix = Str\lowercase($match['prefix']);
            $suffix = Str\lowercase($match['suffix']);
            $field = $match['field'];
            $this->parameters[$name] = $field === '' ? null : $field;
            $this->labels[] = shape(
                'prefix' => $prefix,
                'suffix' => $suffix,
                'parameter' => $name,
            );
            $normalized[] = $prefix.'{'.$name.'}'.$suffix;
        }
        $this->pattern = Str\join($normalized, '.');
    }

    public function pattern(): string {
        return $this->pattern;
    }

    public function bindingFields(): dict<string, ?string> {
        return $this->parameters;
    }

    public static function host(string $origin): string {
        return Str\split(Str\split($origin, '://', 2)[1] ?? '', ':', 2)[0];
    }

    public function match(string $host): ?dict<string, string> {
        $labels = Str\split($host, '.');
        if (
            C\count($labels) !== C\count($this->labels) ||
            Str\length($host) > 253
        )
            return null;
        $parameters = dict[];
        foreach ($this->labels as $index => $part) {
            $label = $labels[$index];
            if (!self::validLabel($label)) return null;
            $prefix = $part['prefix'];
            $suffix = $part['suffix'];
            $parameter = $part['parameter'] ?? null;
            if ($parameter is null) {
                if ($label !== $prefix) return null;
                continue;
            }
            $length =
                Str\length($label) - Str\length($prefix) - Str\length($suffix);
            if (
                $length <= 0 ||
                !Str\starts_with($label, $prefix) ||
                !Str\ends_with($label, $suffix)
            ) return null;
            $parameters[$parameter] =
                Str\slice($label, Str\length($prefix), $length);
        }
        return $parameters;
    }

    public function render(dict<string, string> $parameters): string {
        $labels = vec[];
        foreach ($this->labels as $part) {
            $parameter = $part['parameter'] ?? null;
            $value = '';
            if ($parameter is nonnull) {
                $value = Str\lowercase($parameters[$parameter] ?? '');
                invariant(
                    Regex\matches($value, re'/^[a-z0-9-]+$/D'),
                    'Missing or invalid route domain parameter %s',
                    $parameter,
                );
            }
            $label = $part['prefix'].$value.$part['suffix'];
            invariant(self::validLabel($label), 'Invalid route domain label');
            $labels[] = $label;
        }
        $host = Str\join($labels, '.');
        invariant(Str\length($host) <= 253, 'Route domain is too long');
        return $host;
    }

    private static function validLabel(string $label): bool {
        return Regex\matches(
            $label,
            re'/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/D',
        );
    }
}
