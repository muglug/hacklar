namespace Illuminate\Http\Concerns;

use namespace HH\Lib\{C, Regex, Str, Vec};

case type OfferedContentTypes = string | vec<string>;

type AcceptMediaRange = shape('media' => string, 'quality' => float);

trait InteractsWithContentTypes {
    abstract public function header(
        string $key,
        ?string $default = null,
    ): ?string;

    public function isJson(): bool {
        return self::containsJsonType($this->header('content-type') ?? '');
    }

    public function ajax(): bool {
        return $this->header('x-requested-with') === 'XMLHttpRequest';
    }

    public function pjax(): bool {
        $value = $this->header('x-pjax');
        return $value is nonnull && $value !== '' && $value !== '0';
    }

    public function expectsJson(): bool {
        return (
            $this->ajax() && !$this->pjax() && $this->acceptsAnyContentType()
        ) ||
            $this->wantsJson();
    }

    public function wantsJson(): bool {
        $media = self::firstAcceptedMedia($this->acceptMediaRanges());
        return $media is nonnull && self::containsJsonType($media);
    }

    public function acceptsAnyContentType(): bool {
        $ranges = $this->acceptMediaRanges();
        return $ranges is null ||
            self::isAnyMedia(self::firstAcceptedMedia($ranges));
    }

    public function acceptsJson(): bool {
        return $this->accepts('application/json');
    }

    public function acceptsHtml(): bool {
        return $this->accepts('text/html');
    }

    public function accepts(OfferedContentTypes $contentTypes): bool {
        $ranges = $this->acceptMediaRanges();
        if ($ranges is null) return true;
        $types = $contentTypes is string ? vec[$contentTypes] : $contentTypes;
        if (C\is_empty($types)) {
            return C\any(
                $ranges,
                $range ==> $range['quality'] > 0.0 &&
                    self::isAnyMedia($range['media']),
            );
        }
        return self::negotiateMedia($types, $ranges, false) is nonnull;
    }

    public function prefers(OfferedContentTypes $contentTypes): ?string {
        $types = $contentTypes is string ? vec[$contentTypes] : $contentTypes;
        $ranges = $this->acceptMediaRanges();
        return $ranges is null
            ? ($types[0] ?? null)
            : self::negotiateMedia($types, $ranges, true);
    }

    public static function matchesType(string $actual, string $type): bool {
        if ($actual === $type) return true;
        $parts = Str\split($actual, '/');
        $subtype = $parts[1] ?? null;
        return $subtype is nonnull &&
            \preg_match(
                '#'.
                \preg_quote($parts[0], '#').
                '/.+\+'.
                \preg_quote($subtype, '#').
                '#',
                $type,
            ) ===
                1;
    }

    private static function containsJsonType(string $type): bool {
        $media = Str\lowercase($type);
        return Str\contains($media, '/json') || Str\contains($media, '+json');
    }

    private static function isAnyMedia(?string $media): bool {
        return $media === '*/*' || $media === '*';
    }

    private static function firstAcceptedMedia(
        ?vec<AcceptMediaRange> $ranges,
    ): ?string {
        $media = null;
        $quality = 0.0;
        foreach ($ranges ?? vec[] as $range) {
            if ($range['quality'] > $quality) {
                $media = $range['media'];
                $quality = $range['quality'];
            }
        }
        return $media;
    }

    private static function mediaSpecificity(
        string $media,
        string $candidate,
        bool $forPreference,
    ): int {
        if ($media === $candidate) return 3;
        if (
            $forPreference
                ? self::matchesType($candidate, $media)
                : self::matchesType($media, $candidate)
        ) {
            return 2;
        }
        if ($media === Str\split($candidate, '/', 2)[0].'/*') return 1;
        return self::isAnyMedia($media) ? 0 : -1;
    }

    private static function negotiateMedia(
        vec<string> $offered,
        vec<AcceptMediaRange> $ranges,
        bool $forPreference,
    ): ?string {
        $best = null;
        $bestQuality = 0.0;
        $bestPosition = \PHP_INT_MAX;
        foreach ($offered as $type) {
            // Preferences may name a format, as Laravel's prefers() maps
            // them through Symfony's getMimeType().
            $candidate = Str\lowercase(
                $forPreference ? self::getMimeType($type) ?? $type : $type,
            );
            $specificity = -1;
            $quality = 0.0;
            $position = 0;
            foreach ($ranges as $i => $range) {
                $match = self::mediaSpecificity(
                    $range['media'],
                    $candidate,
                    $forPreference,
                );
                $q = $range['quality'];
                if (
                    $match < 0 ||
                    $match < $specificity ||
                    ($match === $specificity && $q <= $quality)
                ) {
                    continue;
                }
                // The most specific range controls quality, including an explicit refusal.
                $specificity = $match;
                $quality = $q;
                $position = $i;
            }
            if (
                $quality > 0.0 &&
                (
                    $quality > $bestQuality ||
                    ($quality === $bestQuality && $position < $bestPosition)
                )
            ) {
                $best = $type;
                $bestQuality = $quality;
                $bestPosition = $position;
            }
        }
        return $best;
    }

    public function getAcceptableContentTypes(): vec<string> {
        $ranges = $this->acceptMediaRanges() ?? vec[];
        $indexed = Vec\map_with_key(
            $ranges,
            ($index, $range) ==> tuple($index, $range),
        );
        $sorted = Vec\sort(
            $indexed,
            ($a, $b) ==> {
                $order = $b[1]['quality'] <=> $a[1]['quality'];
                return $order !== 0 ? $order : $a[0] <=> $b[0];
            },
        );
        return Vec\map(
            Vec\filter($sorted, $entry ==> $entry[1]['quality'] > 0.0),
            $entry ==> $entry[1]['media'],
        );
    }

    public function format(string $default = 'html'): string {
        foreach ($this->getAcceptableContentTypes() as $type) {
            $format = self::formatOf($type);
            if ($format is nonnull) return $format;
        }
        return $default;
    }

    // Symfony's getMimeType: the primary MIME type of a format.
    public static function getMimeType(string $format): ?string {
        switch ($format) {
            case 'html':
                return 'text/html';
            case 'txt':
                return 'text/plain';
            case 'js':
                return 'application/javascript';
            case 'css':
                return 'text/css';
            case 'json':
                return 'application/json';
            case 'jsonld':
                return 'application/ld+json';
            case 'xml':
                return 'text/xml';
            case 'rdf':
                return 'application/rdf+xml';
            case 'atom':
                return 'application/atom+xml';
            case 'rss':
                return 'application/rss+xml';
            case 'form':
                return 'application/x-www-form-urlencoded';
            default:
                return null;
        }
    }

    private static function formatOf(string $mime): ?string {
        $mime = Str\trim(Str\split($mime, ';', 2)[0]);
        switch ($mime) {
            case 'text/html':
            case 'application/xhtml+xml':
                return 'html';
            case 'text/plain':
                return 'txt';
            case 'application/javascript':
            case 'application/x-javascript':
            case 'text/javascript':
                return 'js';
            case 'text/css':
                return 'css';
            case 'application/json':
            case 'application/x-json':
                return 'json';
            case 'application/ld+json':
                return 'jsonld';
            case 'text/xml':
            case 'application/xml':
            case 'application/x-xml':
                return 'xml';
            case 'application/rdf+xml':
                return 'rdf';
            case 'application/atom+xml':
                return 'atom';
            case 'application/rss+xml':
                return 'rss';
            case 'application/x-www-form-urlencoded':
            case 'multipart/form-data':
                return 'form';
            default:
                return null;
        }
    }

    public function wantsMarkdown(): bool {
        $first = C\first($this->getAcceptableContentTypes());
        return $first is nonnull && Str\starts_with($first, 'text/markdown');
    }

    public function acceptsMarkdown(): bool {
        return $this->accepts('text/markdown');
    }

    private function acceptMediaRanges(): ?vec<AcceptMediaRange> {
        $accept = Str\trim($this->header('accept') ?? '');
        if ($accept === '') return null;
        $ranges = vec[];
        foreach (self::splitAccept($accept) as $parts) {
            $media = Str\lowercase(Str\trim($parts[0]));
            if ($media === '') continue;
            $quality = 1.0;
            foreach (Vec\drop($parts, 1) as $parameter) {
                $pair = Str\split($parameter, '=', 2);
                if (Str\lowercase(Str\trim($pair[0])) !== 'q') continue;
                $weight = Str\trim($pair[1] ?? '');
                if (
                    Str\length($weight) >= 2 &&
                    Str\starts_with($weight, '"') &&
                    Str\ends_with($weight, '"')
                ) {
                    $weight = Str\slice($weight, 1, Str\length($weight) - 2);
                }
                $quality = Regex\matches(
                    $weight,
                    re'/^(?:0(?:\.[0-9]{0,3})?|1(?:\.0{0,3})?)$/D',
                )
                    ? (float)$weight
                    : 0.0;
            }
            $ranges[] = shape('media' => $media, 'quality' => $quality);
        }
        return $ranges;
    }

    private static function splitAccept(string $accept): vec<vec<string>> {
        $ranges = vec[];
        $parts = vec[];
        $quoted = false;
        $escaped = false;
        $start = 0;
        for ($i = 0, $length = Str\length($accept); $i < $length; $i++) {
            $character = $accept[$i];
            if ($escaped) {
                $escaped = false;
            } else if ($quoted && $character === '\\') {
                $escaped = true;
            } else if ($character === '"') {
                $quoted = !$quoted;
            } else if (!$quoted && ($character === ';' || $character === ',')) {
                $parts[] = Str\slice($accept, $start, $i - $start);
                $start = $i + 1;
                if ($character === ',') {
                    $ranges[] = $parts;
                    $parts = vec[];
                }
            }
        }
        $parts[] = Str\slice($accept, $start);
        $ranges[] = $parts;
        return $ranges;
    }
}
