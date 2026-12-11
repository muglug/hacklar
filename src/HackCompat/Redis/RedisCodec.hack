namespace HackCompat\Redis;

use namespace HH\Lib\{C, Dict, Str, Vec};

/**
 * Argument encoders and RESP2 reply decoders for the typed Redis command
 * methods bin/redis-commands writes into RedisCommands. Each decoder turns
 * the reply into the value phpredis hands a Laravel user, where Hack can
 * spell it: a nil bulk reply is null (phpredis' false), a float reply is
 * parsed, a flat field/value array reply is a dict. A reply of another
 * shape fails the invariant instead of being coerced.
 */
final abstract class RedisCodec {
    // A number as Redis parses it.
    public static function number(num $value): string {
        if ($value is int) return (string)$value;
        if ($value === \INF) return '+inf';
        if ($value === -\INF) return '-inf';
        return \var_export($value, true) as string;
    }

    public static function numbers(vec<num> $values): vec<string> {
        return Vec\map($values, $value ==> self::number($value));
    }

    // Field/value pairs, flattened.
    public static function pairs(
        KeyedContainer<string, string> $pairs,
    ): vec<string> {
        $args = vec[];
        foreach ($pairs as $field => $value) {
            $args[] = $field;
            $args[] = $value;
        }
        return $args;
    }

    // Member => score pairs as ZADD takes them: the score first.
    public static function scores(
        KeyedContainer<string, num> $scores,
    ): vec<string> {
        $args = vec[];
        foreach ($scores as $member => $score) {
            $args[] = self::number($score);
            $args[] = (string)$member;
        }
        return $args;
    }

    // GEOSEARCH's origin and shape: a member or a longitude and latitude,
    // and a radius or a width and height.
    public static function geoShape(
        vec<string> $position,
        vec<num> $shape,
        string $unit,
    ): vec<string> {
        invariant(
            C\count($position) === 1 || C\count($position) === 2,
            'Expected a member or a longitude and latitude',
        );
        invariant(
            C\count($shape) === 1 || C\count($shape) === 2,
            'Expected a radius or a width and height',
        );
        return Vec\concat(
            C\count($position) === 1
                ? vec['FROMMEMBER', $position[0]]
                : vec['FROMLONLAT', $position[0], $position[1]],
            C\count($shape) === 1 ? vec['BYRADIUS'] : vec['BYBOX'],
            self::numbers($shape),
            vec[$unit],
        );
    }

    public static function int(mixed $reply): int {
        invariant($reply is int, 'Expected an integer Redis reply');
        return $reply;
    }

    public static function nullableInt(mixed $reply): ?int {
        invariant(
            $reply is null || $reply is int,
            'Expected an integer or nil Redis reply',
        );
        return $reply;
    }

    // An integer reply of 1 or 0.
    public static function bool(mixed $reply): bool {
        return self::int($reply) !== 0;
    }

    // OK, or nil when a condition (SET NX) prevented the write.
    public static function ok(mixed $reply): bool {
        invariant(
            $reply is null || $reply === 'OK',
            'Expected OK or a nil Redis reply',
        );
        return $reply is nonnull;
    }

    // A status reply, such as "Background saving started".
    public static function status(mixed $reply): bool {
        invariant($reply is string, 'Expected a status Redis reply');
        return true;
    }

    public static function string(mixed $reply): string {
        invariant($reply is string, 'Expected a string Redis reply');
        return $reply;
    }

    public static function nullableString(mixed $reply): ?string {
        invariant(
            $reply is null || $reply is string,
            'Expected a string or nil Redis reply',
        );
        return $reply;
    }

    public static function float(mixed $reply): float {
        return self::parseFloat(self::string($reply));
    }

    public static function nullableFloat(mixed $reply): ?float {
        $reply = self::nullableString($reply);
        return $reply is null ? null : self::parseFloat($reply);
    }

    public static function strings(mixed $reply): vec<string> {
        return Vec\map(self::array($reply), $item ==> self::string($item));
    }

    public static function nullableStrings(mixed $reply): vec<?string> {
        return
            Vec\map(self::array($reply), $item ==> self::nullableString($item));
    }

    // An array reply, or nil when a blocking command timed out.
    public static function nullableStringList(mixed $reply): ?vec<string> {
        return $reply is null ? null : self::strings($reply);
    }

    public static function ints(mixed $reply): vec<int> {
        return Vec\map(self::array($reply), $item ==> self::int($item));
    }

    public static function bools(mixed $reply): vec<bool> {
        return Vec\map(self::array($reply), $item ==> self::bool($item));
    }

    public static function nullableFloats(mixed $reply): vec<?float> {
        return
            Vec\map(self::array($reply), $item ==> self::nullableFloat($item));
    }

    // A flat field/value array reply, as HGETALL returns it.
    public static function map(mixed $reply): dict<string, string> {
        $items = self::strings($reply);
        $map = dict[];
        for ($i = 0; $i + 1 < C\count($items); $i += 2) {
            $map[$items[$i]] = $items[$i + 1];
        }
        return $map;
    }

    // A flat member/score array reply, as ZPOPMIN returns it.
    public static function scoreMap(mixed $reply): dict<string, float> {
        return Dict\map(self::map($reply), $score ==> self::parseFloat($score));
    }

    // INFO's "field:value" lines; section headers are dropped.
    public static function info(mixed $reply): dict<string, string> {
        $info = dict[];
        foreach (Str\split(self::string($reply), "\n") as $line) {
            $line = Str\trim($line);
            if ($line === '' || Str\starts_with($line, '#')) continue;
            $pair = Str\split($line, ':', 2);
            if (C\count($pair) === 2) $info[$pair[0]] = $pair[1];
        }
        return $info;
    }

    // SCAN and SSCAN: the next cursor and the page of names.
    public static function scan(mixed $reply): (string, vec<string>) {
        $page = self::array($reply);
        invariant(C\count($page) === 2, 'Expected a SCAN reply');
        return tuple(self::string($page[0]), self::strings($page[1]));
    }

    // HSCAN: the next cursor and a page of fields and values.
    public static function hashScan(
        mixed $reply,
    ): (string, dict<string, string>) {
        $page = self::array($reply);
        invariant(C\count($page) === 2, 'Expected an HSCAN reply');
        return tuple(self::string($page[0]), self::map($page[1]));
    }

    // ZSCAN: the next cursor and a page of members and scores.
    public static function sortedSetScan(
        mixed $reply,
    ): (string, dict<string, float>) {
        $page = self::array($reply);
        invariant(C\count($page) === 2, 'Expected a ZSCAN reply');
        return tuple(self::string($page[0]), self::scoreMap($page[1]));
    }

    // LMPOP and BLMPOP: the key and the popped elements, or null.
    public static function keyedList(mixed $reply): ?(string, vec<string>) {
        if ($reply is null) return null;
        $pop = self::array($reply);
        invariant(C\count($pop) === 2, 'Expected an LMPOP reply');
        return tuple(self::string($pop[0]), self::strings($pop[1]));
    }

    // ZMPOP and BZMPOP: the key and the popped members and scores, or null.
    public static function keyedScores(
        mixed $reply,
    ): ?(string, dict<string, float>) {
        if ($reply is null) return null;
        $pop = self::array($reply);
        invariant(C\count($pop) === 2, 'Expected a ZMPOP reply');
        $scores = dict[];
        foreach (self::array($pop[1]) as $pair) {
            $pair = self::strings($pair);
            invariant(C\count($pair) === 2, 'Expected a member and score');
            $scores[$pair[0]] = self::parseFloat($pair[1]);
        }
        return tuple(self::string($pop[0]), $scores);
    }

    // GEOPOS: each member's longitude and latitude, or null.
    public static function positions(mixed $reply): vec<?(float, float)> {
        return Vec\map(
            self::array($reply),
            $item ==> {
                if ($item is null) return null;
                $position = self::strings($item);
                invariant(C\count($position) === 2, 'Expected a GEOPOS pair');
                return tuple(
                    self::parseFloat($position[0]),
                    self::parseFloat($position[1]),
                );
            },
        );
    }

    // XRANGE and XREVRANGE: entry fields by entry id, as phpredis returns
    // them.
    public static function entries(
        mixed $reply,
    ): dict<string, dict<string, string>> {
        $entries = dict[];
        foreach (self::array($reply) as $entry) {
            $entry = self::array($entry);
            invariant(C\count($entry) === 2, 'Expected a stream entry');
            $entries[self::string($entry[0])] = self::map($entry[1]);
        }
        return $entries;
    }

    // XREAD and XREADGROUP: entries by stream key, or null when a blocking
    // read timed out.
    public static function streams(
        mixed $reply,
    ): ?dict<string, dict<string, dict<string, string>>> {
        if ($reply is null) return null;
        $streams = dict[];
        foreach (self::array($reply) as $stream) {
            $stream = self::array($stream);
            invariant(C\count($stream) === 2, 'Expected a stream reply');
            $streams[self::string($stream[0])] = self::entries($stream[1]);
        }
        return $streams;
    }

    // Any reply, for commands whose reply shape depends on their options.
    public static function reply(
        \Hacklar\RedisReply $reply,
    ): \Hacklar\RedisReply {
        return $reply;
    }

    private static function array(mixed $reply): vec<mixed> {
        invariant($reply is vec<_>, 'Expected an array Redis reply');
        return $reply;
    }

    private static function parseFloat(string $value): float {
        $lower = Str\lowercase($value);
        if ($lower === 'inf' || $lower === '+inf') return \INF;
        if ($lower === '-inf') return -\INF;
        invariant(\is_numeric($value), 'Expected a numeric Redis reply');
        return (float)$value;
    }
}
