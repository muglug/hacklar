namespace Illuminate\Support;

use namespace HH\Lib\{Str as HStr, Vec};
use type Illuminate\Support\Collection;

/**
 * Laravel's Illuminate\Support\Stringable, the fluent wrapper Str::of()
 * returns. Methods delegate to Str and return a new Stringable. Left out:
 * what Str leaves out (markdown, inlineMarkdown) and what needs magic
 * (__get, Macroable). toDate() returns a DateTimeImmutable rather than a
 * Carbon instance, and the ArrayAccess methods are called by name, as
 * Hack has no offset syntax for objects. Laravel's when() and unless() come from Conditionable,
 * whose callbacks change the instance in place; a Stringable never
 * changes, so here they return the callback's result, or this instance
 * when that is null, as Laravel's do. pipe() takes a callback only, not
 * a callable string.
 */
final class Stringable implements \StringishObject, \JsonSerializable {
    use \Illuminate\Support\Traits\Tappable;

    public function __construct(private string $value = '') {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function after(string $search): Stringable {
        return new Stringable(Str::after($this->value, $search));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function afterLast(string $search): Stringable {
        return new Stringable(Str::afterLast($this->value, $search));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function append(string ...$values): Stringable {
        return new Stringable($this->value.HStr\join($values, ''));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function newLine(int $count = 1): Stringable {
        return $this->append(HStr\repeat(\PHP_EOL, $count));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function basename(string $suffix = ''): Stringable {
        return new Stringable(\basename($this->value, $suffix));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function charAt(int $index): ?string {
        return Str::charAt($this->value, $index);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function chopStart(StringOrIterable $needle): Stringable {
        return new Stringable(Str::chopStart($this->value, $needle));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function chopEnd(StringOrIterable $needle): Stringable {
        return new Stringable(Str::chopEnd($this->value, $needle));
    }

    // Laravel's class_basename(): the class name without its namespace.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function classBasename(): Stringable {
        return new Stringable(\basename(HStr\replace($this->value, '\\', '/')));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function before(string $search): Stringable {
        return new Stringable(Str::before($this->value, $search));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function beforeLast(string $search): Stringable {
        return new Stringable(Str::beforeLast($this->value, $search));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function between(string $from, string $to): Stringable {
        return new Stringable(Str::between($this->value, $from, $to));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function betweenFirst(string $from, string $to): Stringable {
        return new Stringable(Str::betweenFirst($this->value, $from, $to));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function camel(): Stringable {
        return new Stringable(Str::camel($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function contains(
        StringOrIterable $needles,
        bool $ignoreCase = false,
    ): bool {
        return Str::contains($this->value, $needles, $ignoreCase);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function containsAll(
        Traversable<string> $needles,
        bool $ignoreCase = false,
    ): bool {
        return Str::containsAll($this->value, $needles, $ignoreCase);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function doesntContain(
        StringOrIterable $needles,
        bool $ignoreCase = false,
    ): bool {
        return Str::doesntContain($this->value, $needles, $ignoreCase);
    }

    // The mode defaults to MB_CASE_FOLD, which HHVM lacks the constant for.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function convertCase(
        int $mode = 3,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $encoding = 'UTF-8',
    ): Stringable {
        return new Stringable(Str::convertCase($this->value, $mode, $encoding));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function deduplicate(StringOrIterable $characters = ' '): Stringable {
        return new Stringable(Str::deduplicate($this->value, $characters));
    }

    // HHVM's dirname() has no levels argument, so it is applied once per
    // level.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dirname(int $levels = 1): Stringable {
        $path = $this->value;
        for ($i = 0; $i < $levels; $i++) {
            $parent = \dirname($path);
            if ($parent === $path) break;
            $path = $parent;
        }
        return new Stringable($path);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function endsWith(StringOrIterable $needles): bool {
        return Str::endsWith($this->value, $needles);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function doesntEndWith(StringOrIterable $needles): bool {
        return Str::doesntEndWith($this->value, $needles);
    }

    // Whether the string is identical to the value, a string or Stringable.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function exactly(mixed $value): bool {
        if ($value is Stringable) $value = $value->toString();
        return $this->value === $value;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function excerpt(
        string $phrase = '',
        shape(?'radius' => int, ?'omission' => string) $options = shape(),
    ): ?string {
        return Str::excerpt($this->value, $phrase, $options);
    }

    // PHP's explode(), which rejects an empty delimiter.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function explode(
        string $delimiter,
        int $limit = \PHP_INT_MAX,
    ): Collection<int, string> {
        if ($delimiter === '')
            throw new \InvalidArgumentException(
                'explode(): Argument #1 ($separator) cannot be empty',
            );
        return new Collection(vec(\explode($delimiter, $this->value, $limit)));
    }

    // Chunks of that many characters for an integer pattern, otherwise
    // preg_split()'s segments. PREG_SPLIT_OFFSET_CAPTURE is not supported,
    // since the segments are strings.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function split(
        arraykey $pattern,
        /* HAKANA_IGNORE[UnusedParameter] Passed to preg_split. */
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $limit = -1,
        /* HAKANA_IGNORE[UnusedParameter] Passed to preg_split. */
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $flags = 0,
    ): Collection<int, string> {
        if ($pattern is int || \ctype_digit($pattern)) {
            $size = (int)$pattern;
            $length = Str::length($this->value);
            $chunks = vec[];
            for ($start = 0; $start < $length; $start += $size)
                $chunks[] = Str::substr($this->value, $start, $size);
            return new Collection($chunks);
        }
        /* HAKANA_IGNORE[NonLiteralRegex] Laravel takes the pattern. */
        $segments = \preg_split($pattern, $this->value, $limit, $flags);
        if (!($segments is Traversable<_>)) return new Collection(vec[]);
        return new Collection(Vec\map($segments, $s ==> $s as string));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function finish(string $cap): Stringable {
        return new Stringable(Str::finish($this->value, $cap));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function is(
        StringOrIterable $pattern,
        bool $ignoreCase = false,
    ): bool {
        return Str::is($pattern, $this->value, $ignoreCase);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isAscii(): bool {
        return Str::isAscii($this->value);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isJson(): bool {
        return Str::isJson($this->value);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isUrl(vec<string> $protocols = vec[]): bool {
        return Str::isUrl($this->value, $protocols);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isUuid(?arraykey $version = null): bool {
        return Str::isUuid($this->value, $version);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isUlid(): bool {
        return Str::isUlid($this->value);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isEmpty(): bool {
        return $this->value === '';
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isNotEmpty(): bool {
        return !$this->isEmpty();
    }

    // Laravel's blank() for a string: empty after PHP's trim().
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isBlank(): bool {
        return HStr\trim($this->value) === '';
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isNotBlank(): bool {
        return !$this->isBlank();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function kebab(): Stringable {
        return new Stringable(Str::kebab($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function length(?string $encoding = null): int {
        return Str::length($this->value, $encoding);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function limit(
        int $limit = 100,
        string $end = '...',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $preserveWords = false,
    ): Stringable {
        return new Stringable(
            Str::limit($this->value, $limit, $end, $preserveWords),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function lower(): Stringable {
        return new Stringable(Str::lower($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function mask(
        string $character,
        int $index,
        ?int $length = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $encoding = 'UTF-8',
    ): Stringable {
        return new Stringable(
            Str::mask($this->value, $character, $index, $length, $encoding),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function match(string $pattern): Stringable {
        return new Stringable(Str::match($pattern, $this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isMatch(StringOrIterable $pattern): bool {
        return Str::isMatch($pattern, $this->value);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function matchAll(string $pattern): Collection<int, string> {
        return Str::matchAll($pattern, $this->value);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function test(string $pattern): bool {
        return $this->isMatch($pattern);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function numbers(): Stringable {
        return new Stringable(Str::numbers($this->value) as string);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function padBoth(int $length, string $pad = ' '): Stringable {
        return new Stringable(Str::padBoth($this->value, $length, $pad));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function padLeft(int $length, string $pad = ' '): Stringable {
        return new Stringable(Str::padLeft($this->value, $length, $pad));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function padRight(int $length, string $pad = ' '): Stringable {
        return new Stringable(Str::padRight($this->value, $length, $pad));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function parseCallback(?string $default = null): (string, ?string) {
        return Str::parseCallback($this->value, $default);
    }

    // Wraps the callback's result, cast to a string as Laravel casts it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pipe((function(Stringable): mixed) $callback): Stringable {
        return new Stringable(self::stringOf($callback($this)));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function position(
        string $needle,
        int $offset = 0,
        ?string $encoding = null,
    ): ?int {
        return Str::position($this->value, $needle, $offset, $encoding);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function prepend(string ...$values): Stringable {
        return new Stringable(HStr\join($values, '').$this->value);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function remove(
        StringOrIterable $search,
        bool $caseSensitive = true,
    ): Stringable {
        return new Stringable(
            Str::remove($search, $this->value, $caseSensitive) as string,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function reverse(): Stringable {
        return new Stringable(Str::reverse($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function repeat(int $times): Stringable {
        return new Stringable(Str::repeat($this->value, $times));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replace(
        StringOrIterable $search,
        StringOrIterable $replace,
        bool $caseSensitive = true,
    ): Stringable {
        return new Stringable(
            Str::replace($search, $replace, $this->value, $caseSensitive)
                as string,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceArray(
        string $search,
        Traversable<string> $replace,
    ): Stringable {
        return
            new Stringable(Str::replaceArray($search, $replace, $this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceFirst(string $search, string $replace): Stringable {
        return
            new Stringable(Str::replaceFirst($search, $replace, $this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceStart(string $search, string $replace): Stringable {
        return
            new Stringable(Str::replaceStart($search, $replace, $this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceLast(string $search, string $replace): Stringable {
        return
            new Stringable(Str::replaceLast($search, $replace, $this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceEnd(string $search, string $replace): Stringable {
        return new Stringable(Str::replaceEnd($search, $replace, $this->value));
    }

    // A preg_replace() error gives an empty string, as Laravel's cast of
    // its null does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceMatches(
        StringOrList $pattern,
        MatchReplacement $replace,
        int $limit = -1,
    ): Stringable {
        return new Stringable(
            Str::replaceMatches($pattern, $replace, $this->value, $limit) ?? '',
        );
    }

    // sscanf()'s values, which are ints, floats or strings by the format.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function scan(string $format): Collection<int, mixed> {
        /* HAKANA_IGNORE[PHPStandardLibrary] Laravel calls sscanf. */
        $values = \sscanf($this->value, $format);
        if (!($values is Traversable<_>)) return new Collection(vec[]);
        return new Collection(vec($values));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function squish(): Stringable {
        return new Stringable(Str::squish($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function start(string $prefix): Stringable {
        return new Stringable(Str::start($this->value, $prefix));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function stripTags(?string $allowedTags = null): Stringable {
        return new Stringable(\strip_tags($this->value, $allowedTags ?? ''));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function upper(): Stringable {
        return new Stringable(Str::upper($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function title(): Stringable {
        return new Stringable(Str::title($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function headline(): Stringable {
        return new Stringable(Str::headline($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function initials(bool $capitalize = false): Stringable {
        return new Stringable(Str::initials($this->value, $capitalize));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function apa(): Stringable {
        return new Stringable(Str::apa($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function slug(
        string $separator = '-',
        ?string $language = 'en',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $dictionary = dict['@' => 'at'],
    ): Stringable {
        return new Stringable(
            Str::slug($this->value, $separator, $language, $dictionary),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function snake(string $delimiter = '_'): Stringable {
        return new Stringable(Str::snake($this->value, $delimiter));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function startsWith(StringOrIterable $needles): bool {
        return Str::startsWith($this->value, $needles);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function doesntStartWith(StringOrIterable $needles): bool {
        return Str::doesntStartWith($this->value, $needles);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function studly(bool $normalize = false): Stringable {
        return new Stringable(Str::studly($this->value, $normalize));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function pascal(bool $normalize = false): Stringable {
        return new Stringable(Str::pascal($this->value, $normalize));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function plural(
        PluralCount $count = 2,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $prependCount = false,
    ): Stringable {
        return new Stringable(Str::plural($this->value, $count, $prependCount));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pluralStudly(PluralCount $count = 2): Stringable {
        return new Stringable(Str::pluralStudly($this->value, $count));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pluralPascal(PluralCount $count = 2): Stringable {
        return new Stringable(Str::pluralStudly($this->value, $count));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function singular(): Stringable {
        return new Stringable(Str::singular($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function counted(PluralCount $count): Stringable {
        return new Stringable(Str::counted($this->value, $count));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function substr(
        int $start,
        ?int $length = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $encoding = 'UTF-8',
    ): Stringable {
        return new Stringable(
            Str::substr($this->value, $start, $length, $encoding),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function substrCount(
        string $needle,
        int $offset = 0,
        ?int $length = null,
    ): int {
        return Str::substrCount($this->value, $needle, $offset, $length);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function substrReplace(
        SubstrReplaceStrings $replace,
        SubstrReplaceOffsets $offset = 0,
        SubstrReplaceLengths $length = null,
    ): Stringable {
        return new Stringable(
            Str::substrReplace($this->value, $replace, $offset, $length)
                as string,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function swap(dict<string, string> $map): Stringable {
        return new Stringable(Str::swap($map, $this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function take(int $limit): Stringable {
        if ($limit < 0) return $this->substr($limit);
        return $this->substr(0, $limit);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function trim(?string $characters = null): Stringable {
        return new Stringable(Str::trim($this->value, $characters));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function ltrim(?string $characters = null): Stringable {
        return new Stringable(Str::ltrim($this->value, $characters));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function rtrim(?string $characters = null): Stringable {
        return new Stringable(Str::rtrim($this->value, $characters));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function lcfirst(): Stringable {
        return new Stringable(Str::lcfirst($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ucfirst(): Stringable {
        return new Stringable(Str::ucfirst($this->value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ucwords(string $separators = " \t\r\n\f\v"): Stringable {
        return new Stringable(Str::ucwords($this->value, $separators));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ucsplit(): Collection<int, string> {
        return new Collection(Str::ucsplit($this->value));
    }

    // Runs the callback when the value is truthy, otherwise the default,
    // passing this instance and the value; returns the callback's result,
    // or this instance when there is none or it returns null.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function when(
        mixed $value = null,
        ?(function(Stringable, mixed): ?Stringable) $callback = null,
        ?(function(Stringable, mixed): ?Stringable) $default = null,
    ): Stringable {
        $run = self::truthy($value) ? $callback : $default;
        if ($run is null) return $this;
        return $run($this, $value) ?? $this;
    }

    // when() with the condition reversed.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function unless(
        mixed $value = null,
        ?(function(Stringable, mixed): ?Stringable) $callback = null,
        ?(function(Stringable, mixed): ?Stringable) $default = null,
    ): Stringable {
        $run = self::truthy($value) ? $default : $callback;
        if ($run is null) return $this;
        return $run($this, $value) ?? $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenContains(
        StringOrIterable $needles,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->contains($needles), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenContainsAll(
        Traversable<string> $needles,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return
            $this->whenTrue($this->containsAll($needles), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenEmpty(
        (function(Stringable): ?Stringable) $callback,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->isEmpty(), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenNotEmpty(
        (function(Stringable): ?Stringable) $callback,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->isNotEmpty(), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenEndsWith(
        StringOrIterable $needles,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->endsWith($needles), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenDoesntEndWith(
        StringOrIterable $needles,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue(
            $this->doesntEndWith($needles),
            $callback,
            $default,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenExactly(
        mixed $value,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->exactly($value), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenNotExactly(
        mixed $value,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue(!$this->exactly($value), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenIs(
        StringOrIterable $pattern,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->is($pattern), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenIsAscii(
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->isAscii(), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenIsUuid(
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->isUuid(), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenIsUlid(
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->isUlid(), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenStartsWith(
        StringOrIterable $needles,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return
            $this->whenTrue($this->startsWith($needles), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenDoesntStartWith(
        StringOrIterable $needles,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue(
            $this->doesntStartWith($needles),
            $callback,
            $default,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenTest(
        string $pattern,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default = null,
    ): Stringable {
        return $this->whenTrue($this->test($pattern), $callback, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function words(int $words = 100, string $end = '...'): Stringable {
        return new Stringable(Str::words($this->value, $words, $end));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function wordCount(?string $characters = null): int {
        return Str::wordCount($this->value, $characters);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function wordWrap(
        int $characters = 75,
        string $break = "\n",
        bool $cutLongWords = false,
    ): Stringable {
        return new Stringable(
            Str::wordWrap($this->value, $characters, $break, $cutLongWords),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function wrap(string $before, ?string $after = null): Stringable {
        return new Stringable(Str::wrap($this->value, $before, $after));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function unwrap(string $before, ?string $after = null): Stringable {
        return new Stringable(Str::unwrap($this->value, $before, $after));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toHtmlString(): HtmlString {
        return new HtmlString($this->value);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toBase64(): Stringable {
        return new Stringable(Str::toBase64($this->value));
    }

    // Invalid input gives an empty string, as Laravel's cast of false does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function fromBase64(bool $strict = false): Stringable {
        return new Stringable(Str::fromBase64($this->value, $strict) ?? '');
    }

    // HHVM's hash() returns false for an unknown algorithm, which throws
    // here as PHP's ValueError does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hash(string $algorithm): Stringable {
        $hash = \hash($algorithm, $this->value);
        if (!($hash is string))
            throw new \InvalidArgumentException(
                'hash(): Argument #1 ($algo) must be a valid hashing algorithm',
            );
        return new Stringable($hash);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function value(): string {
        return $this->toString();
    }

    public function toString()[]: string {
        return $this->value;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toInteger(
        /* HAKANA_IGNORE[UnusedParameter] Passed to intval. */
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $base = 10,
    ): int {
        return \intval($this->value, $base);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toFloat(): float {
        return (float)$this->value;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toBoolean(): bool {
        return \filter_var($this->value, \FILTER_VALIDATE_BOOLEAN) === true;
    }

    // Get the underlying string value as a Uri instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toUri(): Uri {
        return Uri::of($this->value);
    }

    // Transliterate the string to ASCII, as Str::ascii() does.
    public function ascii(string $language = 'en'): Stringable {
        return new Stringable(Str::ascii($this->value, $language));
    }

    // Transliterate the string to its closest ASCII representation.
    public function transliterate(
        ?string $unknown = '?',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?bool $strict = false,
    ): Stringable {
        return
            new Stringable(Str::transliterate($this->value, $unknown, $strict));
    }

    // Encrypt the string with the Crypt facade's encrypter.
    public function encrypt(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $serialize = false,
    ): Stringable {
        return new Stringable(
            \Illuminate\Support\Facades\Crypt::encrypt(
                $this->value,
                $serialize,
            ),
        );
    }

    // Decrypt the string with the Crypt facade's encrypter.
    public function decrypt(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $serialize = false,
    ): Stringable {
        $decrypted = \Illuminate\Support\Facades\Crypt::decrypt(
            $this->value,
            $serialize,
        );
        return new Stringable(
            $decrypted is string
                ? $decrypted
                : (string)($decrypted as arraykey),
        );
    }

    // Parse the string as a date, with the format when one is given.
    // Laravel returns a Carbon instance; this is a DateTimeImmutable, and
    // a string that is not a date, or does not match the format, throws an
    // InvalidArgumentException (Carbon's InvalidFormatException).
    public function toDate(
        ?string $format = null,
        ?string $tz = null,
    ): \DateTimeImmutable {
        $zone = $tz is null ? null : new \DateTimeZone($tz);
        if ($format is null) {
            try {
                return new \DateTimeImmutable($this->value, $zone);
            } catch (\Exception $e) {
                throw new \InvalidArgumentException($e->getMessage());
            }
        }
        $date =
            \DateTimeImmutable::createFromFormat($format, $this->value, $zone);
        if (!($date is \DateTimeImmutable))
            throw new \InvalidArgumentException(
                'The date does not match the format '.$format.'.',
            );
        return $date;
    }

    // Laravel's ArrayAccess over the string's bytes. Hack has no offset
    // syntax for objects, so these are called by name; offsets count from
    // the end when negative, as PHP's string offsets do.
    public function offsetExists(int $offset): bool {
        $length = HStr\length($this->value);
        return $offset < $length && $offset >= -$length;
    }

    // An offset outside the string gives '', as PHP's read does (with a
    // warning).
    public function offsetGet(int $offset): string {
        if (!$this->offsetExists($offset)) return '';
        return $this->value[$this->byteIndex($offset)];
    }

    // Replace the byte at the offset with the value's first byte, padding
    // with spaces past the end, as PHP does.
    public function offsetSet(int $offset, string $value): void {
        if ($value === '')
            throw
                new \Error('Cannot assign an empty string to a string offset');
        $length = HStr\length($this->value);
        if ($offset < -$length) return;
        $index = $this->byteIndex($offset);
        $padded = $index >= $length
            ? HStr\pad_right($this->value, $index + 1)
            : $this->value;
        $this->value = HStr\splice($padded, $value[0], $index, 1);
    }

    // PHP cannot unset string offsets.
    public function offsetUnset(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API; the unset always fails. */
        int $offset,
    ): void {
        throw new \Error('Cannot unset string offsets');
    }

    // Writes the string and any extra values to standard output, as
    // Laravel's dump() does through VarDumper.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dump(mixed ...$args): this {
        \var_dump($this->value);
        foreach ($args as $arg)
            \var_dump($arg);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Exits the process, so tests cannot call it. */
    public function dd(mixed ...$args): noreturn {
        $this->dump(...$args);
        exit(1);
    }

    public function jsonSerialize(): string {
        return $this->__toString();
    }

    public function __toString(): string {
        return $this->value;
    }

    private function byteIndex(int $offset): int {
        return $offset < 0 ? HStr\length($this->value) + $offset : $offset;
    }

    private function whenTrue(
        bool $condition,
        (function(Stringable): ?Stringable) $callback,
        ?(function(Stringable): ?Stringable) $default,
    ): Stringable {
        $run = $condition ? $callback : $default;
        if ($run is null) return $this;
        return $run($this) ?? $this;
    }

    // PHP truthiness, as Conditionable tests the value.
    private static function truthy(mixed $value): bool {
        if ($value is null || $value === false) return false;
        if ($value is int) return $value !== 0;
        if ($value is float) return $value !== 0.0;
        if ($value is string) return $value !== '' && $value !== '0';
        if ($value is Container<_>) return !\HH\Lib\C\is_empty($value);
        return true;
    }

    // PHP's string cast of a pipe() result.
    private static function stringOf(mixed $value): string {
        if ($value is string) return $value;
        if ($value is \StringishObject) return $value->__toString();
        if ($value is null || $value === false) return '';
        if ($value === true) return '1';
        if ($value is num) return (string)$value;
        throw new \InvalidArgumentException(
            'The pipe() callback must return a string, number, bool, null or '.
            'Stringable.',
        );
    }
}
