namespace Hacklar;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Pagination\Cursor;
type CursorPage<T> = shape(
    'data' => vec<T>,
    'next_cursor' => ?string,
    'previous_cursor' => ?string,
);

final class Pagination {
    public function __construct(
        private \Illuminate\Http\Request $request,
        private string $parameter = 'page',
        private bool $withQueryString = false,
    ) {}
    public function number(): int {
        $text = $this->request->query[$this->parameter] ?? '1';
        $n = (int)$text;
        if ($n < 1 || (string)$n !== $text)
            throw new \Hacklar\HttpError(422, 'Invalid page number');
        return $n;
    }
    public function url(?arraykey $position): ?string {
        if ($position is null) return null;
        $query = $this->withQueryString ? $this->request->query : dict[];
        $query[$this->parameter] = (string)$position;
        return $this->request->path.'?'.\http_build_query($query);
    }
    public static function buildUrl(
        string $path,
        dict<arraykey, mixed> $query,
        ?string $fragment,
    ): string {
        return $path.
            (Str\contains($path, '?') ? '&' : '?').
            \http_build_query($query, '', '&', \PHP_QUERY_RFC3986).
            ($fragment is null || $fragment === '' ? '' : '#'.$fragment);
    }

    public static function encode(mixed $data, int $options): string {
        $encoded = \json_encode($data, $options);
        invariant($encoded is string, 'Cannot encode paginator data');
        return $encoded;
    }

    public static function legacyCursor(
        string $token,
        dict<string, \Hacklar\Direction> $order,
    ): ?Cursor {
        $parts = self::decodePayload($token);
        if (
            !($parts is dict<_, _>) ||
            !C\contains_key($parts, 'previous') ||
            !C\contains_key($parts, 'order') ||
            !C\contains_key($parts, 'values')
        ) return null;
        list($previous, $values) = self::decodeParts($parts, $order);
        return
            new Cursor(Dict\associate(Vec\keys($order), $values), !$previous);
    }

    public static function offset(int $page, int $size): int {
        invariant(
            $page > 0 &&
                $size > 0 &&
                $page - 1 <= \HH\Lib\Math\int_div(\PHP_INT_MAX, $size),
            'Invalid pagination bounds',
        );
        return ($page - 1) * $size;
    }
    public static function token(
        \HackCompat\RawRow $row,
        dict<string, \Hacklar\Direction> $order,
        bool $previous,
    ): string {
        $values = vec[];
        foreach ($order as $column => $_) {
            $v = \Hacklar\Value::scalar($row[$column] ?? null);
            invariant($v is nonnull, 'Cursor columns must be non-null');
            $values[] = $v;
        }
        $bytes = \json_encode(
            shape(
                'previous' => $previous,
                'order' => $order,
                'values' => $values,
            ),
        );
        invariant($bytes is string, 'Cannot encode cursor');
        return Str\trim_right(
            Str\replace(
                Str\replace(\base64_encode($bytes), '+', '-'),
                '/',
                '_',
            ),
            '=',
        );
    }
    public static function decode(
        string $token,
        dict<string, \Hacklar\Direction> $order,
    ): (bool, vec<\HackCompat\Scalar>) {
        return self::decodeParts(self::decodePayload($token), $order);
    }

    private static function decodeParts(
        mixed $parts,
        dict<string, \Hacklar\Direction> $order,
    ): (bool, vec<\HackCompat\Scalar>) {
        if (!($parts is dict<_, _>))
            throw new \Hacklar\HttpError(422, 'Invalid pagination cursor');
        $previous = $parts['previous'] ?? null;
        $ordering = $parts['order'] ?? null;
        $columns = $parts['values'] ?? null;
        if (!($previous is bool))
            throw new \Hacklar\HttpError(422, 'Invalid cursor direction');
        if ($ordering !== $order)
            throw new \Hacklar\HttpError(422, 'Cursor order does not match');
        if (!($columns is vec<_>))
            throw new \Hacklar\HttpError(422, 'Invalid cursor columns');
        if (C\count($columns) !== C\count($order))
            throw new \Hacklar\HttpError(422, 'Invalid cursor width');
        $values = vec[];
        foreach ($columns as $v) {
            if (!($v is arraykey || $v is float))
                throw new \Hacklar\HttpError(422, 'Invalid cursor value');
            $values[] = $v;
        }
        return tuple($previous, $values);
    }

    private static function decodePayload(string $token): mixed {
        $bytes = \base64_decode(
            Str\replace(Str\replace($token, '-', '+'), '_', '/'),
            true,
        );
        return $bytes is string
            ? \json_decode($bytes, true, 512, \JSON_FB_HACK_ARRAYS)
            : null;
    }
}
