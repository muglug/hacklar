namespace Illuminate\Support;

use namespace HH\Lib\{C, Dict, Math, SecureRandom, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Support\Collection;

// Laravel's string|iterable<string> needles, patterns and subjects: a
// Collection or any other Traversable is accepted where Laravel takes an
// iterable.
case type StringOrIterable = string | Traversable<string>;

// What replace(), remove() and numbers() return: a string for a string
// subject, a list for a list of subjects (Laravel's string|string[]).
case type StringOrList = string | vec<string>;

// substrReplace()'s string|string[] subjects and replacements.
case type SubstrReplaceStrings = string | KeyedContainer<arraykey, string>;

// substrReplace()'s int|int[] offsets.
case type SubstrReplaceOffsets = int | KeyedContainer<arraykey, int>;

// substrReplace()'s int|int[]|null lengths.
case type SubstrReplaceLengths = null | int | KeyedContainer<arraykey, int>;

// What substrReplace() returns: a string, or the subjects by their keys.
case type SubstrReplaced = string | dict<arraykey, string>;

// replaceMatches()'s replacement: a string, a list of them for a list of
// patterns, or a callback given each match (Laravel's Closure).
case type MatchReplacement = string
    | vec<string>
    | (function(dict<arraykey, string>): string);

/**
 * Laravel's Illuminate\Support\Str. Methods that need CommonMark
 * (markdown, inlineMarkdown) are not ported, nor is Macroable; ascii and
 * transliterate use ICU's transforms where Laravel uses voku's tables. UUIDs and
 * ULIDs are strings here, as there is no ramsey/uuid UuidInterface or
 * Symfony Ulid object; orderedUuid() keeps ramsey's timestamp-first
 * COMB layout. The pluralizing methods (plural, singular, counted,
 * pluralStudly, pluralPascal) use Pluralizer, and plural()'s prepended
 * count is formatted with Number::format. Where Laravel returns false (charAt, position,
 * fromBase64) these return null, and PHP's ValueError is an
 * InvalidArgumentException, which HHVM has instead.
 */
final class Str {
    // The list of characters that are considered "invisible" in strings.
    const string INVISIBLE_CHARACTERS =
        '\x{0009}\x{0020}\x{00A0}\x{00AD}\x{034F}\x{061C}\x{115F}\x{1160}\x{17B4}\x{17B5}\x{180E}\x{2000}\x{2001}\x{2002}\x{2003}\x{2004}\x{2005}\x{2006}\x{2007}\x{2008}\x{2009}\x{200A}\x{200B}\x{200C}\x{200D}\x{200E}\x{200F}\x{202F}\x{205F}\x{2060}\x{2061}\x{2062}\x{2063}\x{2064}\x{2065}\x{206A}\x{206B}\x{206C}\x{206D}\x{206E}\x{206F}\x{3000}\x{2800}\x{3164}\x{FEFF}\x{FFA0}\x{1D159}\x{1D173}\x{1D174}\x{1D175}\x{1D176}\x{1D177}\x{1D178}\x{1D179}\x{1D17A}\x{E0020}';

    // PHP's default trim() characters, written as regex escapes: HHVM ends
    // a pattern at a literal NUL byte.
    const string TRIM_DEFAULT_CHARACTERS = ' \n\r\t\x0B\x00';

    private static dict<string, dict<string, string>> $snakeCache = dict[];
    private static dict<string, string> $camelCache = dict[];
    private static dict<string, string> $studlyCache = dict[];
    private static ?(function(int): string) $randomStringFactory = null;
    private static ?(function(): string) $uuidFactory = null;
    private static ?(function(): string) $ulidFactory = null;
    private static ?\Transliterator $transliterator = null;

    // voku's letters for the languages whose rules differ from ICU's
    // defaults.
    const dict<string, dict<string, string>> ASCII_LANGUAGE_MAPS = dict[
        'de' => dict[
            'ä' => 'ae',
            'ö' => 'oe',
            'ü' => 'ue',
            'Ä' => 'Ae',
            'Ö' => 'Oe',
            'Ü' => 'Ue',
            'ß' => 'ss',
        ],
        'bg' => dict[
            'а' => 'a',
            'А' => 'A',
            'б' => 'b',
            'Б' => 'B',
            'в' => 'v',
            'В' => 'V',
            'г' => 'g',
            'Г' => 'G',
            'д' => 'd',
            'Д' => 'D',
            'е' => 'e',
            'Е' => 'E',
            'ж' => 'zh',
            'Ж' => 'Zh',
            'з' => 'z',
            'З' => 'Z',
            'и' => 'i',
            'И' => 'I',
            'й' => 'y',
            'Й' => 'Y',
            'к' => 'k',
            'К' => 'K',
            'л' => 'l',
            'Л' => 'L',
            'м' => 'm',
            'М' => 'M',
            'н' => 'n',
            'Н' => 'N',
            'о' => 'o',
            'О' => 'O',
            'п' => 'p',
            'П' => 'P',
            'р' => 'r',
            'Р' => 'R',
            'с' => 's',
            'С' => 'S',
            'т' => 't',
            'Т' => 'T',
            'у' => 'u',
            'У' => 'U',
            'ф' => 'f',
            'Ф' => 'F',
            'х' => 'h',
            'Х' => 'H',
            'ц' => 'ts',
            'Ц' => 'Ts',
            'ч' => 'ch',
            'Ч' => 'Ch',
            'ш' => 'sh',
            'Ш' => 'Sh',
            'щ' => 'sht',
            'Щ' => 'Sht',
            'ъ' => 'a',
            'Ъ' => 'A',
            'ь' => 'y',
            'Ь' => 'Y',
            'ю' => 'yu',
            'Ю' => 'Yu',
            'я' => 'ya',
            'Я' => 'Ya',
        ],
    ];

    // The negative and double circled numbers, which have no NFKC form.
    const dict<string, string> ASCII_ENCLOSED_NUMBERS = dict[
        '⓫' => '11',
        '⓬' => '12',
        '⓭' => '13',
        '⓮' => '14',
        '⓯' => '15',
        '⓰' => '16',
        '⓱' => '17',
        '⓲' => '18',
        '⓳' => '19',
        '⓴' => '20',
        '⓵' => '1',
        '⓶' => '2',
        '⓷' => '3',
        '⓸' => '4',
        '⓹' => '5',
        '⓺' => '6',
        '⓻' => '7',
        '⓼' => '8',
        '⓽' => '9',
        '⓾' => '10',
        '⓿' => '0',
    ];

    // Get a new stringable object from the given string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function of(string $string): Stringable {
        return new Stringable($string);
    }

    // Return the remainder of a string after the first occurrence of a
    // given value.
    public static function after(string $subject, string $search): string {
        return $search === ''
            ? $subject
            : C\lastx(Str\split($subject, $search, 2));
    }

    // Return the remainder of a string after the last occurrence of a given
    // value.
    public static function afterLast(string $subject, string $search): string {
        if ($search === '') return $subject;
        $position = \mb_strrpos($subject, $search);
        if (!($position is int)) return $subject;
        return self::substr($subject, $position + self::length($search));
    }

    // Get the portion of a string before the first occurrence of a given
    // value.
    public static function before(string $subject, string $search): string {
        if ($search === '') return $subject;
        $position = Str\search($subject, $search);
        return $position is null ? $subject : Str\slice($subject, 0, $position);
    }

    // Get the portion of a string before the last occurrence of a given
    // value.
    public static function beforeLast(string $subject, string $search): string {
        if ($search === '') return $subject;
        $position = \mb_strrpos($subject, $search);
        if (!($position is int)) return $subject;
        return self::substr($subject, 0, $position);
    }

    // Get the portion of a string between two given values.
    public static function between(
        string $subject,
        string $from,
        string $to,
    ): string {
        if ($from === '' || $to === '') return $subject;
        return self::beforeLast(self::after($subject, $from), $to);
    }

    // Get the smallest possible portion of a string between two given
    // values.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function betweenFirst(
        string $subject,
        string $from,
        string $to,
    ): string {
        if ($from === '' || $to === '') return $subject;
        return self::before(self::after($subject, $from), $to);
    }

    // Convert a value to camel case.
    public static function camel(string $value): string {
        $cached = self::$camelCache[$value] ?? null;
        if ($cached is nonnull) return $cached;
        $camel = self::lcfirst(self::studly($value));
        self::$camelCache[$value] = $camel;
        return $camel;
    }

    // Get the character at the specified index, or null (Laravel's false)
    // when it is out of range.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function charAt(string $subject, int $index): ?string {
        $length = self::length($subject);
        if ($index < 0 ? $index < -$length : $index > $length - 1) return null;
        return (string)\mb_substr($subject, $index, 1);
    }

    // Remove the given string(s) if it exists at the start of the haystack.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function chopStart(
        string $subject,
        StringOrIterable $needle,
    ): string {
        foreach (self::values($needle) as $n) {
            if ($n !== '' && Str\starts_with($subject, $n))
                return self::substr($subject, self::length($n));
        }
        return $subject;
    }

    // Remove the given string(s) if it exists at the end of the haystack.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function chopEnd(
        string $subject,
        StringOrIterable $needle,
    ): string {
        foreach (self::values($needle) as $n) {
            if ($n !== '' && Str\ends_with($subject, $n))
                return self::substr($subject, 0, -self::length($n));
        }
        return $subject;
    }

    // Determine if a given string contains a given substring.
    public static function contains(
        string $haystack,
        StringOrIterable $needles,
        bool $ignoreCase = false,
    ): bool {
        if ($ignoreCase) $haystack = self::lower($haystack);
        foreach (self::values($needles) as $needle) {
            if ($ignoreCase) $needle = self::lower($needle);
            if ($needle !== '' && Str\contains($haystack, $needle)) return true;
        }
        return false;
    }

    // Determine if a given string contains all array values.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function containsAll(
        string $haystack,
        Traversable<string> $needles,
        bool $ignoreCase = false,
    ): bool {
        $any = false;
        foreach ($needles as $needle) {
            $any = true;
            if (!self::contains($haystack, $needle, $ignoreCase)) return false;
        }
        return $any;
    }

    // Determine if a given string doesn't contain a given substring.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function doesntContain(
        string $haystack,
        StringOrIterable $needles,
        bool $ignoreCase = false,
    ): bool {
        return !self::contains($haystack, $needles, $ignoreCase);
    }

    // Convert the case of a string. The default mode is PHP's
    // MB_CASE_FOLD (3); HHVM's mbstring has only MB_CASE_UPPER, LOWER and
    // TITLE, so folding is lower-casing and the _SIMPLE modes (4-7) are
    // their full forms.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function convertCase(
        string $string,
        int $mode = 3,
        ?string $encoding = 'UTF-8',
    ): string {
        if ($mode < 0 || $mode > 7)
            throw new \InvalidArgumentException(
                'mb_convert_case(): Argument #2 ($mode) must be one of the MB_CASE_* constants',
            );
        $mode = $mode % 4;
        if ($mode === 3) return (string)\mb_strtolower($string, $encoding);
        return (string)\mb_convert_case($string, $mode, $encoding);
    }

    // Replace consecutive instances of a given character with a single
    // character in the given string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function deduplicate(
        string $string,
        StringOrIterable $characters = ' ',
    ): string {
        return C\reduce(
            self::values($characters),
            ($carry, $character) ==> self::pregReplace(
                '/'.self::quote($character, '/').'+/u',
                $character,
                $carry,
            ) as string,
            $string,
        );
    }

    // Determine if a given string ends with a given substring.
    public static function endsWith(
        string $haystack,
        StringOrIterable $needles,
    ): bool {
        foreach (self::values($needles) as $needle) {
            if ($needle !== '' && Str\ends_with($haystack, $needle))
                return true;
        }
        return false;
    }

    // Determine if a given string doesn't end with a given substring.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function doesntEndWith(
        string $haystack,
        StringOrIterable $needles,
    ): bool {
        return !self::endsWith($haystack, $needles);
    }

    // Extracts an excerpt from text that matches the first instance of a
    // phrase.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function excerpt(
        string $text,
        string $phrase = '',
        shape(?'radius' => int, ?'omission' => string) $options = shape(),
    ): ?string {
        $radius = $options['radius'] ?? 100;
        $omission = $options['omission'] ?? '...';
        $matches = self::pregMatch(
            '/^(.*?)('.self::quote($phrase, '/').')(.*)$/iu',
            $text,
        );
        if ($matches is null) return null;

        $start = Str\trim_left($matches[1] ?? '');
        $startWithRadius = self::ltrim(self::substr(
            $start,
            Math\maxva(self::length($start) - $radius, 0),
            $radius,
        ));
        if ($startWithRadius !== $start)
            $startWithRadius = $omission.$startWithRadius;

        $end = Str\trim_right($matches[3] ?? '');
        $endWithRadius = self::rtrim(self::substr($end, 0, $radius));
        if ($endWithRadius !== $end) $endWithRadius .= $omission;

        return $startWithRadius.($matches[2] ?? '').$endWithRadius;
    }

    // Cap a string with a single instance of a given value.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function finish(string $value, string $cap): string {
        if ($cap === '') return $value;
        if (!Str\ends_with($value, $cap)) return $value.$cap;
        if (!Str\ends_with($value, $cap.$cap)) return $value;
        $quoted = self::quote($cap, '/');
        return self::pregReplace('/(?:'.$quoted.')+$/u', '', $value) as string.
            $cap;
    }

    // Wrap the string with the given strings.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function wrap(
        string $value,
        string $before,
        ?string $after = null,
    ): string {
        return $before.$value.($after ?? $before);
    }

    // Unwrap the string with the given strings.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function unwrap(
        string $value,
        string $before,
        ?string $after = null,
    ): string {
        if (self::startsWith($value, $before))
            $value = self::substr($value, self::length($before));
        $after ??= $before;
        if (self::endsWith($value, $after))
            $value = self::substr($value, 0, -self::length($after));
        return $value;
    }

    // Determine if a given string matches a given pattern, where *
    // matches anything.
    public static function is(
        StringOrIterable $pattern,
        string $value,
        bool $ignoreCase = false,
    ): bool {
        foreach (self::values($pattern) as $pattern) {
            // If the given value is an exact match we can of course return
            // true right from the beginning. Otherwise, we will translate
            // asterisks and do an actual pattern match against the two
            // strings to see if they match.
            if ($pattern === '*' || $pattern === $value) return true;
            if ($ignoreCase && self::lower($pattern) === self::lower($value))
                return true;
            $pattern = Str\replace(self::quote($pattern, '#'), '\\*', '.*');
            if (
                self::pregMatches(
                    '#^'.$pattern.'\z#'.($ignoreCase ? 'isu' : 'su'),
                    $value,
                )
            )
                return true;
        }
        return false;
    }

    // Transliterate a UTF-8 value to ASCII. Laravel uses voku's tables;
    // here ICU's Any-Latin and Latin-ASCII transforms do, after NFKC and
    // voku's rules for the enclosed numbers and, for 'de' and 'bg', those
    // languages' letters. Characters with no ASCII form are removed.
    public static function ascii(
        string $value,
        string $language = 'en',
    ): string {
        return self::toAscii($value, $language, '');
    }

    // Transliterate a string to its closest ASCII representation,
    // replacing each character that has none with $unknown. Strict and
    // lenient modes both use ICU, as voku's strict mode does when intl is
    // installed.
    public static function transliterate(
        string $string,
        ?string $unknown = '?',
        /* HAKANA_IGNORE[UnusedParameter] Both modes use ICU. */
        ?bool $strict = false,
    ): string {
        return self::toAscii($string, null, $unknown ?? '');
    }

    // Translate the given message to a Stringable, through the Lang
    // facade's translator (Laravel's __()). A key that resolves to a group
    // of lines gives the key.
    public static function trans(
        string $key,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
    ): Stringable {
        $line = \Illuminate\Support\Facades\Lang::get($key, $replace, $locale);
        return new Stringable($line is string ? $line : $key);
    }

    // Determine if a given string is 7 bit ASCII, as voku's
    // ASCII::is_ascii decides it.
    public static function isAscii(string $value): bool {
        return \preg_match('/[^\x09\x10\x13\x0A\x0D\x20-\x7E]/', $value) !== 1;
    }

    // Determine if a given value is valid JSON.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function isJson(mixed $value): bool {
        if (!($value is string)) return false;
        // HHVM's json_decode accepts '' without an error.
        if ($value === '') return false;
        $error = null;
        \json_decode_with_error($value, inout $error, false, 512);
        return $error is null;
    }

    // Determine if a given value is a valid URL.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function isUrl(
        mixed $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<string> $protocols = vec[],
    ): bool {
        if (!($value is string)) return false;

        $protocolList = C\is_empty($protocols)
            ? 'aaa|aaas|about|acap|acct|acd|acr|adiumxtra|adt|afp|afs|aim|amss|android|appdata|apt|ark|attachment|aw|barion|beshare|bitcoin|bitcoincash|blob|bolo|browserext|calculator|callto|cap|cast|casts|chrome|chrome-extension|cid|coap|coap\+tcp|coap\+ws|coaps|coaps\+tcp|coaps\+ws|com-eventbrite-attendee|content|conti|crid|cvs|dab|data|dav|diaspora|dict|did|dis|dlna-playcontainer|dlna-playsingle|dns|dntp|dpp|drm|drop|dtn|dvb|ed2k|elsi|example|facetime|fax|feed|feedready|file|filesystem|finger|first-run-pen-experience|fish|fm|ftp|fuchsia-pkg|geo|gg|git|gizmoproject|go|gopher|graph|gtalk|h323|ham|hcap|hcp|http|https|hxxp|hxxps|hydrazone|iax|icap|icon|im|imap|info|iotdisco|ipn|ipp|ipps|irc|irc6|ircs|iris|iris\.beep|iris\.lwz|iris\.xpc|iris\.xpcs|isostore|itms|jabber|jar|jms|keyparc|lastfm|ldap|ldaps|leaptofrogans|lorawan|lvlt|magnet|mailserver|mailto|maps|market|message|mid|mms|modem|mongodb|moz|ms-access|ms-browser-extension|ms-calculator|ms-drive-to|ms-enrollment|ms-excel|ms-eyecontrolspeech|ms-gamebarservices|ms-gamingoverlay|ms-getoffice|ms-help|ms-infopath|ms-inputapp|ms-lockscreencomponent-config|ms-media-stream-id|ms-mixedrealitycapture|ms-mobileplans|ms-officeapp|ms-people|ms-project|ms-powerpoint|ms-publisher|ms-restoretabcompanion|ms-screenclip|ms-screensketch|ms-search|ms-search-repair|ms-secondary-screen-controller|ms-secondary-screen-setup|ms-settings|ms-settings-airplanemode|ms-settings-bluetooth|ms-settings-camera|ms-settings-cellular|ms-settings-cloudstorage|ms-settings-connectabledevices|ms-settings-displays-topology|ms-settings-emailandaccounts|ms-settings-language|ms-settings-location|ms-settings-lock|ms-settings-nfctransactions|ms-settings-notifications|ms-settings-power|ms-settings-privacy|ms-settings-proximity|ms-settings-screenrotation|ms-settings-wifi|ms-settings-workplace|ms-spd|ms-sttoverlay|ms-transit-to|ms-useractivityset|ms-virtualtouchpad|ms-visio|ms-walk-to|ms-whiteboard|ms-whiteboard-cmd|ms-word|msnim|msrp|msrps|mss|mtqp|mumble|mupdate|mvn|news|nfs|ni|nih|nntp|notes|ocf|oid|onenote|onenote-cmd|opaquelocktoken|openpgp4fpr|pack|palm|paparazzi|payto|pkcs11|platform|pop|pres|prospero|proxy|pwid|psyc|pttp|qb|query|redis|rediss|reload|res|resource|rmi|rsync|rtmfp|rtmp|rtsp|rtsps|rtspu|s3|secondlife|service|session|sftp|sgn|shttp|sieve|simpleledger|sip|sips|skype|smb|sms|smtp|snews|snmp|soap\.beep|soap\.beeps|soldat|spiffe|spotify|ssh|steam|stun|stuns|submit|svn|tag|teamspeak|tel|teliaeid|telnet|tftp|tg|things|thismessage|tip|tn3270|tool|ts3server|turn|turns|tv|udp|unreal|urn|ut2004|v-event|vemmi|ventrilo|videotex|vnc|view-source|wais|webcal|wpid|ws|wss|wtai|wyciwyg|xcon|xcon-userid|xfire|xmlrpc\.beep|xmlrpc\.beeps|xmpp|xri|ymsgr|z39\.50|z39\.50r|z39\.50s'
            : Str\join($protocols, '|');

        /*
         * This pattern is derived from Symfony\Component\Validator\Constraints\UrlValidator (5.0.7).
         *
         * (c) Fabien Potencier <fabien@symfony.com> http://symfony.com
         */
        $pattern = '~^
            (LARAVEL_PROTOCOLS)://                                 # protocol
            (((?:[\_\.\pL\pN-]|%[0-9A-Fa-f]{2})+:)?((?:[\_\.\pL\pN-]|%[0-9A-Fa-f]{2})+)@)?  # basic auth
            (
                (?:
                    (?:
                        (?:[\pL\pN\pS\pM\-\_]++\.)+
                        (?:
                            (?:xn--[a-z0-9-]++)     # punycode in tld
                            |
                            (?:[\pL\pN\pM]++)       # no punycode in tld
                        )
                    )                               # a multi-level domain name
                        |
                    [a-z0-9\-\_]++                  # a single-level domain name
                )\.?
                    |                               # or
                \d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}  # an IP address
                    |                               # or
                \[
                    (?:(?:(?:(?:(?:(?:(?:[0-9a-f]{1,4})):){6})(?:(?:(?:(?:(?:[0-9a-f]{1,4})):(?:(?:[0-9a-f]{1,4})))|(?:(?:(?:(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9]))\.){3}(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9])))))))|(?:(?:::(?:(?:(?:[0-9a-f]{1,4})):){5})(?:(?:(?:(?:(?:[0-9a-f]{1,4})):(?:(?:[0-9a-f]{1,4})))|(?:(?:(?:(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9]))\.){3}(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9])))))))|(?:(?:(?:(?:(?:[0-9a-f]{1,4})))?::(?:(?:(?:[0-9a-f]{1,4})):){4})(?:(?:(?:(?:(?:[0-9a-f]{1,4})):(?:(?:[0-9a-f]{1,4})))|(?:(?:(?:(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9]))\.){3}(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9])))))))|(?:(?:(?:(?:(?:(?:[0-9a-f]{1,4})):){0,1}(?:(?:[0-9a-f]{1,4})))?::(?:(?:(?:[0-9a-f]{1,4})):){3})(?:(?:(?:(?:(?:[0-9a-f]{1,4})):(?:(?:[0-9a-f]{1,4})))|(?:(?:(?:(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9]))\.){3}(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9])))))))|(?:(?:(?:(?:(?:(?:[0-9a-f]{1,4})):){0,2}(?:(?:[0-9a-f]{1,4})))?::(?:(?:(?:[0-9a-f]{1,4})):){2})(?:(?:(?:(?:(?:[0-9a-f]{1,4})):(?:(?:[0-9a-f]{1,4})))|(?:(?:(?:(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9]))\.){3}(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9])))))))|(?:(?:(?:(?:(?:(?:[0-9a-f]{1,4})):){0,3}(?:(?:[0-9a-f]{1,4})))?::(?:(?:[0-9a-f]{1,4})):)(?:(?:(?:(?:(?:[0-9a-f]{1,4})):(?:(?:[0-9a-f]{1,4})))|(?:(?:(?:(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9]))\.){3}(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9])))))))|(?:(?:(?:(?:(?:(?:[0-9a-f]{1,4})):){0,4}(?:(?:[0-9a-f]{1,4})))?::)(?:(?:(?:(?:(?:[0-9a-f]{1,4})):(?:(?:[0-9a-f]{1,4})))|(?:(?:(?:(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9]))\.){3}(?:(?:25[0-5]|(?:[1-9]|1[0-9]|2[0-4])?[0-9])))))))|(?:(?:(?:(?:(?:(?:[0-9a-f]{1,4})):){0,5}(?:(?:[0-9a-f]{1,4})))?::)(?:(?:[0-9a-f]{1,4})))|(?:(?:(?:(?:(?:(?:[0-9a-f]{1,4})):){0,6}(?:(?:[0-9a-f]{1,4})))?::))))
                \]  # an IPv6 address
            )
            (:[0-9]+)?                              # a port (optional)
            (?:/ (?:[\pL\pN\-._\~!$&\'()*+,;=:@]|%[0-9A-Fa-f]{2})* )*          # a path
            (?:\? (?:[\pL\pN\-._\~!$&\'\[\]()*+,;=:@/?]|%[0-9A-Fa-f]{2})* )?   # a query (optional)
            (?:\# (?:[\pL\pN\-._\~!$&\'()*+,;=:@/?]|%[0-9A-Fa-f]{2})* )?       # a fragment (optional)
        $~ixu';

        return self::pregMatches(
            Str\replace($pattern, 'LARAVEL_PROTOCOLS', $protocolList),
            $value,
        );
    }

    // Determine if a given value is a valid UUID, optionally of the given
    // version: 0 or 'nil', 1 to 8, or 'max'. Laravel parses the version
    // with ramsey/uuid, which only counts RFC 4122 UUIDs; this reads the
    // same version and variant nibbles.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function isUuid(mixed $value, ?arraykey $version = null): bool {
        if (!($value is string)) return false;
        if (
            \preg_match(
                '/^[\da-fA-F]{8}-[\da-fA-F]{4}-[\da-fA-F]{4}-[\da-fA-F]{4}-[\da-fA-F]{12}$/D',
                $value,
            ) !==
                1
        )
            return false;
        if ($version is null) return true;

        $hex = Str\lowercase(Str\replace($value, '-', ''));
        $isNil = $hex === Str\repeat('0', 32);
        $isMax = $hex === Str\repeat('f', 32);
        if ($version === 0 || $version === 'nil') return $isNil;
        if ($version === 'max') return $isMax;
        if ($isNil || $isMax) return false;
        // Not an RFC 4122 UUID: ramsey/uuid parses these as nonstandard.
        $variant = (int)\hexdec($hex[16]);
        $parsed = (int)\hexdec($hex[12]);
        if (($variant & 0xC) !== 0x8 || $parsed < 1 || $parsed > 8)
            return false;
        return $parsed === $version;
    }

    // Determine if a given value is a valid ULID, as Symfony's
    // Ulid::isValid decides it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function isUlid(mixed $value): bool {
        if (!($value is string)) return false;
        if (Str\length($value) !== 26) return false;
        if (
            \strspn(
                $value,
                '0123456789ABCDEFGHJKMNPQRSTVWXYZabcdefghjkmnpqrstvwxyz',
            ) !==
                26
        )
            return false;
        return $value[0] <= '7';
    }

    // Convert a string to kebab case.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function kebab(string $value): string {
        return self::snake($value, '-');
    }

    // Return the length of the given string.
    public static function length(
        string $value,
        ?string $encoding = null,
    ): int {
        /* HAKANA_IGNORE[RedundantTypeComparison] hh types it as dynamic. */
        return \mb_strlen($value, $encoding) as int;
    }

    // Limit the number of characters in a string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function limit(
        string $value,
        int $limit = 100,
        string $end = '...',
        bool $preserveWords = false,
    ): string {
        if ((\mb_strwidth($value, 'UTF-8') as int) <= $limit) return $value;
        if (!$preserveWords)
            return Str\trim_right(
                (string)\mb_strimwidth($value, 0, $limit, '', 'UTF-8'),
            ).
                $end;

        $value = Str\trim(
            self::pregReplace('/[\n\r]+/', ' ', (string)\strip_tags($value))
                as string,
        );
        $trimmed = Str\trim_right(
            (string)\mb_strimwidth($value, 0, $limit, '', 'UTF-8'),
        );
        if ((string)\mb_substr($value, $limit, 1, 'UTF-8') === ' ')
            return $trimmed.$end;
        return self::pregReplace('/(.*)\s.*/', '$1', $trimmed) as string.$end;
    }

    // Convert the given string to lower-case.
    public static function lower(string $value): string {
        return (string)\mb_strtolower($value, 'UTF-8');
    }

    // Limit the number of words in a string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function words(
        string $value,
        int $words = 100,
        string $end = '...',
    ): string {
        $matches = self::pregMatch(
            '/^\s*+(?:\S++\s*+){1,'.(string)$words.'}/u',
            $value,
        );
        $match = $matches[0] ?? null;
        if ($match is null || self::length($value) === self::length($match))
            return $value;
        return Str\trim_right($match).$end;
    }

    // Masks a portion of a string with a repeated character.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function mask(
        string $string,
        string $character,
        int $index,
        ?int $length = null,
        string $encoding = 'UTF-8',
    ): string {
        if ($character === '') return $string;
        $segment = self::substr($string, $index, $length, $encoding);
        if ($segment === '') return $string;

        $strlen = self::length($string, $encoding);
        $startIndex = $index;
        if ($index < 0) $startIndex = $index < -$strlen ? 0 : $strlen + $index;

        $start = self::substr($string, 0, $startIndex, $encoding);
        $segmentLen = self::length($segment, $encoding);
        $end =
            self::substr($string, $startIndex + $segmentLen, null, $encoding);
        return $start.
            Str\repeat(self::substr($character, 0, 1, $encoding), $segmentLen).
            $end;
    }

    // Get the string matching the given pattern: its first group, or the
    // whole match.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function match(string $pattern, string $subject): string {
        $matches = self::pregMatch($pattern, $subject);
        if ($matches is null) return '';
        return $matches[1] ?? $matches[0] ?? '';
    }

    // Determine if a given string matches a given pattern.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function isMatch(
        StringOrIterable $pattern,
        string $value,
    ): bool {
        foreach (self::values($pattern) as $pattern) {
            if (self::pregMatches($pattern, $value)) return true;
        }
        return false;
    }

    // Get the strings matching the given pattern: each match's first
    // group, or the whole matches.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function matchAll(
        string $pattern,
        string $subject,
    ): Collection<int, string> {
        $matches = null;
        /* HAKANA_IGNORE[NonLiteralRegex] The caller's pattern, as in Laravel. */
        \preg_match_all_with_matches($pattern, $subject, inout $matches);
        $groups = $matches as KeyedContainer<_, _>;
        $all = $groups[1] ?? $groups[0] ?? vec[];
        $strings = Vec\map($all as Traversable<_>, $match ==> $match as string);
        return new Collection($strings);
    }

    // Remove all non-numeric characters from a string, or from each of a
    // list of strings.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function numbers(StringOrList $value): StringOrList {
        if ($value is string)
            return self::pregReplace('/\D/', '', $value) as string;
        return Vec\map(
            $value,
            $string ==> self::pregReplace('/\D/', '', $string) as string,
        );
    }

    // Pad both sides of a string with another.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function padBoth(
        string $value,
        int $length,
        string $pad = ' ',
    ): string {
        return self::mbStrPad($value, $length, $pad, \STR_PAD_BOTH);
    }

    // Pad the left side of a string with another.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function padLeft(
        string $value,
        int $length,
        string $pad = ' ',
    ): string {
        return self::mbStrPad($value, $length, $pad, \STR_PAD_LEFT);
    }

    // Pad the right side of a string with another.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function padRight(
        string $value,
        int $length,
        string $pad = ' ',
    ): string {
        return self::mbStrPad($value, $length, $pad, \STR_PAD_RIGHT);
    }

    // PHP 8.3's mb_str_pad, which HHVM lacks.
    private static function mbStrPad(
        string $value,
        int $length,
        string $pad,
        int $type,
    ): string {
        $padLength = self::length($pad);
        if ($padLength === 0)
            throw new \InvalidArgumentException(
                'mb_str_pad(): Argument #3 ($pad_string) must be a non-empty string',
            );
        $missing = $length - self::length($value);
        if ($missing <= 0) return $value;
        $left = 0;
        if ($type === \STR_PAD_LEFT) {
            $left = $missing;
        } else if ($type === \STR_PAD_BOTH) {
            $left = Math\int_div($missing, 2);
        }
        $fill = (int $count): string ==>
            Str\repeat($pad, Math\int_div($count, $padLength)).
            self::substr($pad, 0, $count % $padLength);
        return $fill($left).$value.$fill($missing - $left);
    }

    // Parse a Class[@]method style callback into class and method.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function parseCallback(
        string $callback,
        ?string $default = null,
    ): (string, ?string) {
        if (self::contains($callback, "@anonymous\0")) {
            if (self::substrCount($callback, '@') > 1)
                return tuple(
                    self::beforeLast($callback, '@'),
                    self::afterLast($callback, '@'),
                );
            return tuple($callback, $default);
        }
        if (!self::contains($callback, '@')) return tuple($callback, $default);
        $parts = Str\split($callback, '@', 2);
        return tuple($parts[0], $parts[1]);
    }

    // Generate a random, secure password.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function password(
        int $length = 32,
        bool $letters = true,
        bool $numbers = true,
        bool $symbols = true,
        bool $spaces = false,
    ): string {
        $options = Vec\filter_nulls(vec[
            $letters
                ? vec[
                    'a',
                    'b',
                    'c',
                    'd',
                    'e',
                    'f',
                    'g',
                    'h',
                    'i',
                    'j',
                    'k',
                    'l',
                    'm',
                    'n',
                    'o',
                    'p',
                    'q',
                    'r',
                    's',
                    't',
                    'u',
                    'v',
                    'w',
                    'x',
                    'y',
                    'z',
                    'A',
                    'B',
                    'C',
                    'D',
                    'E',
                    'F',
                    'G',
                    'H',
                    'I',
                    'J',
                    'K',
                    'L',
                    'M',
                    'N',
                    'O',
                    'P',
                    'Q',
                    'R',
                    'S',
                    'T',
                    'U',
                    'V',
                    'W',
                    'X',
                    'Y',
                    'Z',
                ]
                : null,
            $numbers
                ? vec['0', '1', '2', '3', '4', '5', '6', '7', '8', '9']
                : null,
            $symbols
                ? vec[
                    '~',
                    '!',
                    '#',
                    '$',
                    '%',
                    '^',
                    '&',
                    '*',
                    '(',
                    ')',
                    '-',
                    '_',
                    '.',
                    ',',
                    '<',
                    '>',
                    '?',
                    '/',
                    '\\',
                    '{',
                    '}',
                    '[',
                    ']',
                    '|',
                    ':',
                    ';',
                ]
                : null,
            $spaces ? vec[' '] : null,
        ]);
        if (C\is_empty($options))
            throw new \InvalidArgumentException(
                'At least one character pool must be enabled.',
            );

        $allCharacters = Vec\flatten($options);
        // One character from each pool, then the rest from any pool.
        $password = Vec\map(
            Vec\take(Vec\shuffle($options), Math\maxva(0, $length)),
            $pool ==> $pool[\random_int(0, C\count($pool) - 1)],
        );
        $remaining = Math\maxva(0, $length - C\count($password));
        for ($i = 0; $i < $remaining; $i++)
            $password[] =
                $allCharacters[\random_int(0, C\count($allCharacters) - 1)];
        return Str\join(Vec\shuffle($password), '');
    }

    // Find the multi-byte safe position of the first occurrence of a given
    // substring in a string, or null (Laravel's false) when there is none.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function position(
        string $haystack,
        string $needle,
        int $offset = 0,
        ?string $encoding = null,
    ): ?int {
        // HHVM's mb_strpos predates negative offsets, which count from the
        // end; PHP 8 rejects offsets outside the haystack.
        $length = self::length($haystack, $encoding);
        if ($offset < 0) $offset += $length;
        if ($offset < 0 || $offset > $length)
            throw new \InvalidArgumentException(
                'mb_strpos(): Argument #3 ($offset) must be contained in argument #1 ($haystack)',
            );
        $position = \mb_strpos($haystack, $needle, $offset, $encoding);
        return $position is int ? $position : null;
    }

    // Generate a more truly "random" alpha-numeric string.
    public static function random(int $length = 16): string {
        $factory = self::$randomStringFactory;
        if ($factory is nonnull) return $factory($length);
        $string = '';
        while (Str\length($string) < $length) {
            $size = $length - Str\length($string);
            $bytes = SecureRandom\string(Math\int_div($size + 2, 3) * 3);
            $string .= Str\slice(
                Str\replace_every(
                    \base64_encode($bytes),
                    dict['/' => '', '+' => '', '=' => ''],
                ),
                0,
                $size,
            );
        }
        return $string;
    }

    // Set the callable that will be used to generate random strings.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function createRandomStringsUsing(
        ?(function(int): string) $factory = null,
    ): void {
        self::$randomStringFactory = $factory;
    }

    // Set the sequence that will be used to generate random strings: the
    // string at each call's position, or else $whenMissing's (by default
    // a random one).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function createRandomStringsUsingSequence(
        KeyedContainer<int, string> $sequence,
        ?(function(int): string) $whenMissing = null,
    ): void {
        $next = new Ref(0);
        $fallback = $whenMissing ??
            (int $length): string ==> {
                $factoryCache = self::$randomStringFactory;
                self::$randomStringFactory = null;
                $randomString = self::random($length);
                self::$randomStringFactory = $factoryCache;
                $next->value++;
                return $randomString;
            };
        self::createRandomStringsUsing((int $length): string ==> {
            if (C\contains_key($sequence, $next->value)) {
                $string = $sequence[$next->value];
                $next->value++;
                return $string;
            }
            return $fallback($length);
        });
    }

    // Indicate that random strings should be created normally and not
    // using a custom factory.
    public static function createRandomStringsNormally(): void {
        self::$randomStringFactory = null;
    }

    // Generate a UUID (version 4).
    public static function uuid(): string {
        $factory = self::$uuidFactory;
        if ($factory is nonnull) return $factory();
        return
            self::formatUuid(\bin2hex(SecureRandom\string(16)) as string, '4');
    }

    // Generate a UUID (version 7), timestamped with $time or now.
    public static function uuid7(?\DateTimeInterface $time = null): string {
        $factory = self::$uuidFactory;
        if ($factory is nonnull) return $factory();
        $prefix = Str\format('%012x', self::milliseconds($time));
        return self::formatUuid($prefix.\bin2hex(SecureRandom\string(10)), '7');
    }

    // Generate a time-ordered UUID: ramsey's COMB generator with the
    // timestamp-first codec, so the first 48 bits are the time in units of
    // ten microseconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function orderedUuid(): string {
        $factory = self::$uuidFactory;
        if ($factory is nonnull) return $factory();
        $timestamp = (int)((float)\microtime(true) * 100000.0);
        return self::formatUuid(
            Str\format('%012x', $timestamp).\bin2hex(SecureRandom\string(10)),
            '4',
        );
    }

    // Set the callable that will be used to generate UUIDs.
    public static function createUuidsUsing(
        ?(function(): string) $factory = null,
    ): void {
        self::$uuidFactory = $factory;
    }

    // Set the sequence that will be used to generate UUIDs: the UUID at
    // each call's position, or else $whenMissing's (by default a new one).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function createUuidsUsingSequence(
        KeyedContainer<int, string> $sequence,
        ?(function(): string) $whenMissing = null,
    ): void {
        $next = new Ref(0);
        $fallback = $whenMissing ??
            (): string ==> {
                $factoryCache = self::$uuidFactory;
                self::$uuidFactory = null;
                $uuid = self::uuid();
                self::$uuidFactory = $factoryCache;
                $next->value++;
                return $uuid;
            };
        self::createUuidsUsing((): string ==> {
            if (C\contains_key($sequence, $next->value)) {
                $uuid = $sequence[$next->value];
                $next->value++;
                return $uuid;
            }
            return $fallback();
        });
    }

    // Always return the same UUID when generating new UUIDs; with a
    // callback, only while it runs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function freezeUuids(
        ?(function(string): mixed) $callback = null,
    ): string {
        $uuid = self::uuid();
        self::createUuidsUsing(() ==> $uuid);
        if ($callback is nonnull) {
            try {
                $callback($uuid);
            } finally {
                self::createUuidsNormally();
            }
        }
        return $uuid;
    }

    // Indicate that UUIDs should be created normally and not using a
    // custom factory.
    public static function createUuidsNormally(): void {
        self::$uuidFactory = null;
    }

    // Generate a ULID, timestamped with $time or now.
    public static function ulid(?\DateTimeInterface $time = null): string {
        $factory = self::$ulidFactory;
        if ($factory is nonnull) return $factory();
        $alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
        $milliseconds = self::milliseconds($time);
        $prefix = '';
        for ($i = 0; $i < 10; $i++) {
            $prefix = $alphabet[$milliseconds & 31].$prefix;
            $milliseconds >>= 5;
        }
        return $prefix.SecureRandom\string(16, $alphabet);
    }

    // Indicate that ULIDs should be created normally and not using a
    // custom factory.
    public static function createUlidsNormally(): void {
        self::$ulidFactory = null;
    }

    // Set the callable that will be used to generate ULIDs.
    public static function createUlidsUsing(
        ?(function(): string) $factory = null,
    ): void {
        self::$ulidFactory = $factory;
    }

    // Set the sequence that will be used to generate ULIDs: the ULID at
    // each call's position, or else $whenMissing's (by default a new one).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function createUlidsUsingSequence(
        KeyedContainer<int, string> $sequence,
        ?(function(): string) $whenMissing = null,
    ): void {
        $next = new Ref(0);
        $fallback = $whenMissing ??
            (): string ==> {
                $factoryCache = self::$ulidFactory;
                self::$ulidFactory = null;
                $ulid = self::ulid();
                self::$ulidFactory = $factoryCache;
                $next->value++;
                return $ulid;
            };
        self::createUlidsUsing((): string ==> {
            if (C\contains_key($sequence, $next->value)) {
                $ulid = $sequence[$next->value];
                $next->value++;
                return $ulid;
            }
            return $fallback();
        });
    }

    // Always return the same ULID when generating new ULIDs; with a
    // callback, only while it runs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function freezeUlids(
        ?(function(string): mixed) $callback = null,
    ): string {
        $ulid = self::ulid();
        self::createUlidsUsing(() ==> $ulid);
        if ($callback is nonnull) {
            try {
                $callback($ulid);
            } finally {
                self::createUlidsNormally();
            }
        }
        return $ulid;
    }

    // Milliseconds since the epoch for $time or now, within the 48 bits
    // that UUIDv7 and ULID timestamps hold.
    private static function milliseconds(?\DateTimeInterface $time): int {
        $value = $time is null
            ? (int)((float)\microtime(true) * 1000.0)
            : (int)$time->format('Uv');
        invariant(
            $value >= 0 && $value <= 281474976710655,
            'Timestamp exceeds 48 bits',
        );
        return $value;
    }

    // Formats 32 hex digits as a UUID with the given version and the RFC
    // 4122 variant.
    private static function formatUuid(string $hex, string $version): string {
        $variant = Str\slice('89ab', ((int)\hexdec($hex[16])) & 3, 1);
        return Str\slice($hex, 0, 8).
            '-'.
            Str\slice($hex, 8, 4).
            '-'.
            $version.
            Str\slice($hex, 13, 3).
            '-'.
            $variant.
            Str\slice($hex, 17, 3).
            '-'.
            Str\slice($hex, 20);
    }

    // Repeat the given string. A negative count throws, as PHP's ValueError.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function repeat(string $string, int $times): string {
        if ($times < 0)
            throw new \InvalidArgumentException(
                'str_repeat(): Argument #2 ($times) must be greater than or equal to 0',
            );
        return Str\repeat($string, $times);
    }

    // Replace a given value in the string sequentially with an array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function replaceArray(
        string $search,
        Traversable<string> $replace,
        string $subject,
    ): string {
        $replace = vec($replace);
        $segments = Str\split($subject, $search);
        $result = $segments[0];
        foreach (Vec\drop($segments, 1) as $index => $segment)
            $result .= ($replace[$index] ?? $search).$segment;
        return $result;
    }

    // Replace the given value in the given string, or in each of the given
    // strings.
    public static function replace(
        StringOrIterable $search,
        StringOrIterable $replace,
        StringOrIterable $subject,
        bool $caseSensitive = true,
    ): StringOrList {
        $search = self::stringOrList($search);
        $replace = self::stringOrList($replace);
        // PHP 8's str_replace and str_ireplace reject this pair; HHVM's
        // would replace with "Array".
        if ($search is string && !($replace is string))
            throw new \TypeError(
                'str_replace(): Argument #2 ($replace) must be of type string when argument #1 ($search) is a string',
            );
        $subjects = $subject is string ? vec[$subject] : vec($subject);
        $replaced = $caseSensitive
            ? Vec\map(
                $subjects,
                $value ==> self::strReplace($search, $replace, $value),
            )
            : self::replaceWhileIgnoringCase($search, $replace, $subjects);
        return $subject is string ? $replaced[0] : $replaced;
    }

    // Replace the given value in the given strings regardless of case.
    protected static function replaceWhileIgnoringCase(
        StringOrList $search,
        StringOrList $replace,
        vec<string> $subjects,
    ): vec<string> {
        $ireplace = () ==> Vec\map(
            $subjects,
            $value ==> self::strIreplace($search, $replace, $value),
        );
        $searches = $search is string ? vec[$search] : $search;
        if (C\every($searches, $term ==> self::isAscii($term)))
            return $ireplace();

        $replacements = $replace is string
            ? Vec\fill(C\count($searches), $replace)
            : $replace;
        foreach (Vec\concat($searches, $replacements, $subjects) as $value) {
            if (\preg_match('//u', $value) !== 1) return $ireplace();
        }

        foreach ($searches as $index => $term) {
            if ($term === '') continue;
            $replacement = $replacements[$index] ?? '';
            $subjects = self::isAscii($term)
                ? Vec\map(
                    $subjects,
                    $value ==> self::strIreplace($term, $replacement, $value),
                )
                : Vec\map(
                    $subjects,
                    $value ==> self::pregReplaceCallback(
                        '/'.self::quote($term, '/').'/iu',
                        $_ ==> $replacement,
                        $value,
                    ) as string,
                );
        }
        return $subjects;
    }

    // Replace the first occurrence of a given value in the string.
    public static function replaceFirst(
        string $search,
        string $replace,
        string $subject,
    ): string {
        if ($search === '') return $subject;
        $position = Str\search($subject, $search);
        if ($position is null) return $subject;
        return Str\splice($subject, $replace, $position, Str\length($search));
    }

    // Replace the first occurrence of the given value if it appears at the
    // start of the string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function replaceStart(
        string $search,
        string $replace,
        string $subject,
    ): string {
        if ($search === '') return $subject;
        if (self::startsWith($subject, $search))
            return self::replaceFirst($search, $replace, $subject);
        return $subject;
    }

    // Replace the last occurrence of a given value in the string.
    public static function replaceLast(
        string $search,
        string $replace,
        string $subject,
    ): string {
        if ($search === '') return $subject;
        $position = Str\search_last($subject, $search);
        if ($position is null) return $subject;
        return Str\splice($subject, $replace, $position, Str\length($search));
    }

    // Replace the last occurrence of a given value if it appears at the end
    // of the string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function replaceEnd(
        string $search,
        string $replace,
        string $subject,
    ): string {
        if ($search === '') return $subject;
        if (self::endsWith($subject, $search))
            return self::replaceLast($search, $replace, $subject);
        return $subject;
    }

    // Replace the patterns matching the given regular expression, with a
    // string, a string per pattern, or a callback's result for each match.
    // The subject is a single string, and null is returned on a regex
    // error, as preg_replace does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function replaceMatches(
        StringOrList $pattern,
        MatchReplacement $replace,
        string $subject,
        int $limit = -1,
    ): ?string {
        if ($replace is string || $replace is vec<_>) {
            /* HAKANA_IGNORE[NonLiteralRegex] The caller's pattern, as in Laravel. */
            return \preg_replace($pattern, $replace, $subject, $limit)
                as ?string;
        }
        $count = null;
        /* HAKANA_IGNORE[NonLiteralRegex] The caller's pattern, as in Laravel. */
        return \preg_replace_callback(
            $pattern,
            $replace,
            $subject,
            $limit,
            /* HAKANA_IGNORE[UnusedInoutAssignment] The count is not wanted. */
            inout $count,
        ) as ?string;
    }

    // Remove any occurrence of the given string in the subject, or in each
    // of the given subjects.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function remove(
        StringOrIterable $search,
        StringOrIterable $subject,
        bool $caseSensitive = true,
    ): StringOrList {
        return self::replace($search, '', $subject, $caseSensitive);
    }

    // Reverse the given string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function reverse(string $value): string {
        return Str\join(
            Vec\reverse(self::split('//u', $value, \PREG_SPLIT_NO_EMPTY)),
            '',
        );
    }

    // Begin a string with a single instance of a given value.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function start(string $value, string $prefix): string {
        if ($prefix === '') return $value;
        if (!Str\starts_with($value, $prefix)) return $prefix.$value;
        if (!Str\starts_with($value, $prefix.$prefix)) return $value;
        $quoted = self::quote($prefix, '/');
        return $prefix.
            self::pregReplace('/^(?:'.$quoted.')+/u', '', $value) as string;
    }

    // Convert the given string to upper-case.
    public static function upper(string $value): string {
        return (string)\mb_strtoupper($value, 'UTF-8');
    }

    // Convert the given string to proper case.
    public static function title(string $value): string {
        return (string)\mb_convert_case($value, \MB_CASE_TITLE, 'UTF-8');
    }

    // Convert the given string to proper case for each word.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function headline(string $value): string {
        $parts = self::split('/\s+/u', $value, \PREG_SPLIT_NO_EMPTY);
        $parts = C\count($parts) > 1
            ? Vec\map($parts, $part ==> self::title($part))
            : Vec\map(
                self::ucsplit(Str\join($parts, '_')),
                $part ==> self::title($part),
            );
        $collapsed = Str\replace_every(
            Str\join($parts, '_'),
            dict['-' => '_', '_' => '_', ' ' => '_'],
        );
        // array_filter drops '0' as well as ''.
        return Str\join(
            Vec\filter(
                Str\split($collapsed, '_'),
                $part ==> $part !== '' && $part !== '0',
            ),
            ' ',
        );
    }

    // Get the "initials" representing each word in the provided string,
    // optionally capitalizing.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function initials(
        string $value,
        bool $capitalize = false,
    ): string {
        $parts = self::split('/\s+/u', $value, \PREG_SPLIT_NO_EMPTY);
        $initials =
            Str\join(Vec\map($parts, $part ==> self::substr($part, 0, 1)), '');
        return $capitalize ? self::upper($initials) : $initials;
    }

    // Convert the given string to APA-style title case.
    //
    // See: https://apastyle.apa.org/style-grammar-guidelines/capitalization/title-case
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function apa(string $value): string {
        if (Str\trim($value) === '') return $value;

        $minorWords = vec[
            'and',
            'as',
            'but',
            'for',
            'if',
            'nor',
            'or',
            'so',
            'yet',
            'a',
            'an',
            'the',
            'at',
            'by',
            'in',
            'of',
            'off',
            'on',
            'per',
            'to',
            'up',
            'via',
            'et',
            'ou',
            'un',
            'une',
            'la',
            'le',
            'les',
            'de',
            'du',
            'des',
            'par',
            'à',
        ];
        $endPunctuation = vec['.', '!', '?', ':', '—', ','];
        $capitalize = (string $word): string ==>
            self::upper(self::substr($word, 0, 1)).self::substr($word, 1);

        $words = self::split('/\s+/u', $value, \PREG_SPLIT_NO_EMPTY);
        $wordCount = C\count($words);
        for ($i = 0; $i < $wordCount; $i++) {
            $lowercaseWord = self::lower($words[$i]);
            if (Str\contains($lowercaseWord, '-')) {
                $hyphenatedWords = Vec\map(
                    Str\split($lowercaseWord, '-'),
                    $part ==> C\contains($minorWords, $part) &&
                        self::length($part) <= 3
                        ? $part
                        : $capitalize($part),
                );
                $words[$i] = Str\join($hyphenatedWords, '-');
            } else if (
                C\contains($minorWords, $lowercaseWord) &&
                self::length($lowercaseWord) <= 3 &&
                !(
                    $i === 0 ||
                    C\contains(
                        $endPunctuation,
                        self::substr($words[$i - 1], -1),
                    )
                )
            ) {
                $words[$i] = $lowercaseWord;
            } else {
                $words[$i] = $capitalize($lowercaseWord);
            }
        }
        return Str\join($words, ' ');
    }

    // Generate a URL friendly "slug" from a given string, transliterated
    // to ASCII in the given language unless it is null.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function slug(
        string $title,
        string $separator = '-',
        ?string $language = 'en',
        dict<string, string> $dictionary = dict['@' => 'at'],
    ): string {
        if ($language is nonnull) $title = self::ascii($title, $language);

        // Convert all dashes/underscores into separator
        $flip = $separator === '-' ? '_' : '-';
        $title = self::pregReplace(
            '!['.self::quote($flip).']+!u',
            $separator,
            $title,
        ) as string;

        // Replace dictionary words
        $title = Str\replace_every(
            $title,
            Dict\map($dictionary, $value ==> $separator.$value.$separator),
        );

        // Remove all characters that are not the separator, letters,
        // numbers, or whitespace
        $title = self::pregReplace(
            '![^'.self::quote($separator).'\pL\pN\s]+!u',
            '',
            self::lower($title),
        ) as string;

        // Replace all separator characters and whitespace by a single
        // separator
        $title = self::pregReplace(
            '!['.self::quote($separator).'\s]+!u',
            $separator,
            $title,
        ) as string;

        return Str\trim($title, $separator);
    }

    // Convert a string to snake case.
    public static function snake(
        string $value,
        string $delimiter = '_',
    ): string {
        $key = $value;
        $cached = self::$snakeCache[$key][$delimiter] ?? null;
        if ($cached is nonnull) return $cached;
        if (!\ctype_lower($value)) {
            $value = self::pregReplace(
                '/\s+/u',
                '',
                // ucwords: its default delimiters, without the locale's
                // title-casing.
                Str\capitalize_words($value, " \t\r\n\f\v"),
            ) as string;
            $value = self::lower(
                self::pregReplace('/(.)(?=[A-Z])/u', '$1'.$delimiter, $value)
                    as string,
            );
        }
        $forKey = self::$snakeCache[$key] ?? dict[];
        $forKey[$delimiter] = $value;
        self::$snakeCache[$key] = $forKey;
        return $value;
    }

    // Remove all whitespace from both ends of a string.
    public static function trim(
        string $value,
        ?string $charlist = null,
    ): string {
        if ($charlist is nonnull) return Str\trim($value, $charlist);
        $whitespace =
            '[\s'.self::INVISIBLE_CHARACTERS.self::TRIM_DEFAULT_CHARACTERS.']';
        // The trailing match may only begin at the first character of a
        // whitespace run, keeping this linear...
        return self::pregReplace(
            '~^'.
            $whitespace.
            '+|'.
            $whitespace.
            '(?<!'.
            $whitespace.
            $whitespace.
            ')'.
            $whitespace.
            '*+$~u',
            '',
            $value,
        ) ??
            Str\trim($value);
    }

    // Remove all whitespace from the beginning of a string.
    public static function ltrim(
        string $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $charlist = null,
    ): string {
        if ($charlist is nonnull) return Str\trim_left($value, $charlist);
        return self::pregReplace(
            '~^[\s'.
            self::INVISIBLE_CHARACTERS.
            self::TRIM_DEFAULT_CHARACTERS.
            ']+~u',
            '',
            $value,
        ) ??
            Str\trim_left($value);
    }

    // Remove all whitespace from the end of a string.
    public static function rtrim(
        string $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $charlist = null,
    ): string {
        if ($charlist is nonnull) return Str\trim_right($value, $charlist);
        $whitespace =
            '[\s'.self::INVISIBLE_CHARACTERS.self::TRIM_DEFAULT_CHARACTERS.']';
        // The match may only begin at the first character of a whitespace
        // run, keeping this linear...
        return self::pregReplace(
            '~'.
            $whitespace.
            '(?<!'.
            $whitespace.
            $whitespace.
            ')'.
            $whitespace.
            '*+$~u',
            '',
            $value,
        ) ??
            Str\trim_right($value);
    }

    // Remove all "extra" blank space from the given string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function squish(string $value): string {
        return self::pregReplace(
            '~(\s|\x{3164}|\x{1160})+~u',
            ' ',
            self::trim($value),
        ) as string;
    }

    // Determine if a given string starts with a given substring.
    public static function startsWith(
        string $haystack,
        StringOrIterable $needles,
    ): bool {
        foreach (self::values($needles) as $needle) {
            if ($needle !== '' && Str\starts_with($haystack, $needle))
                return true;
        }
        return false;
    }

    // Determine if a given string doesn't start with a given substring.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function doesntStartWith(
        string $haystack,
        StringOrIterable $needles,
    ): bool {
        return !self::startsWith($haystack, $needles);
    }

    // Convert a value to studly caps case. With $normalize, all-uppercase
    // words (e.g. acronyms) are lowercased first, so "CBOR" becomes "Cbor"
    // instead of "CBOR".
    public static function studly(
        string $value,
        bool $normalize = false,
    ): string {
        if ($normalize)
            $value = self::pregReplaceCallback(
                '/(^|[-_ \s])([A-Z]+)(?=[-_ \s]|$)/u',
                $m ==> ($m[1] ?? '').self::lower($m[2] ?? ''),
                $value,
            ) as string;

        $key = $value;
        $cached = self::$studlyCache[$key] ?? null;
        if ($cached is nonnull) return $cached;

        $words = self::split(
            '/\s+/u',
            Str\replace_every($value, dict['-' => ' ', '_' => ' ']),
            \PREG_SPLIT_NO_EMPTY,
        );
        $studly = Str\join(Vec\map($words, $word ==> self::ucfirst($word)), '');
        self::$studlyCache[$key] = $studly;
        return $studly;
    }

    // Convert a value to Pascal case.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function pascal(
        string $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $normalize = false,
    ): string {
        return self::studly($value, $normalize);
    }

    // Get the plural form of an English word.
    public static function plural(
        string $value,
        PluralCount $count = 2,
        bool $prependCount = false,
    ): string {
        $count = self::countOf($count);

        return ($prependCount ? Number::format($count).' ' : '').
            Pluralizer::plural($value, $count);
    }

    // Get the plural form of an English word with the count prepended.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function counted(string $value, PluralCount $count): string {
        return self::plural($value, $count, true);
    }

    // Pluralize the last word of an English, studly caps case string.
    public static function pluralStudly(
        string $value,
        PluralCount $count = 2,
    ): string {
        $parts =
            self::split('/(.)(?=[A-Z])/u', $value, \PREG_SPLIT_DELIM_CAPTURE);

        $lastWord = C\lastx($parts);

        return Str\join(Vec\take($parts, C\count($parts) - 1), '').
            self::plural($lastWord, $count);
    }

    // Pluralize the last word of an English, Pascal caps case string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function pluralPascal(
        string $value,
        PluralCount $count = 2,
    ): string {
        return self::pluralStudly($value, $count);
    }

    // Get the singular form of an English word.
    public static function singular(string $value): string {
        return Pluralizer::singular($value);
    }

    // Returns the portion of the string specified by the start and length
    // parameters.
    public static function substr(
        string $string,
        int $start,
        ?int $length = null,
        string $encoding = 'UTF-8',
    ): string {
        return (string)\mb_substr(
            $string,
            $start,
            $length ?? self::length($string, $encoding),
            $encoding,
        );
    }

    // Returns the number of substring occurrences.
    public static function substrCount(
        string $haystack,
        string $needle,
        int $offset = 0,
        ?int $length = null,
    ): int {
        return \substr_count(self::substr($haystack, $offset, $length), $needle)
            as int;
    }

    // Replace text within a portion of a string, or of each of the given
    // strings (by their keys). A single string with an array offset or
    // length throws, as PHP 8's substr_replace does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function substrReplace(
        SubstrReplaceStrings $string,
        SubstrReplaceStrings $replace,
        SubstrReplaceOffsets $offset = 0,
        SubstrReplaceLengths $length = null,
    ): SubstrReplaced {
        $replaceSubstring = (
            string $string,
            string $replace,
            int $offset,
            ?int $length,
        ): string ==> self::substr($string, 0, $offset).
            $replace.
            self::substr(
                self::substr($string, $offset),
                $length ?? self::length($string),
            );

        $replacements = $replace is string ? null : vec($replace);
        $replaceAt = (int $position): string ==>
            $replace is string ? $replace : ($replacements[$position] ?? '');

        if ($string is string) {
            if (!($offset is int))
                throw new \TypeError(
                    'substr_replace(): Argument #3 ($offset) cannot be an array when working on a single string',
                );
            if (!($length is null || $length is int))
                throw new \TypeError(
                    'substr_replace(): Argument #4 ($length) cannot be an array when working on a single string',
                );
            return $replaceSubstring($string, $replaceAt(0), $offset, $length);
        }

        $offsets = $offset is int ? null : vec($offset);
        $lengths = $length is null || $length is int ? null : vec($length);
        $result = dict[];
        $position = 0;
        foreach ($string as $index => $value) {
            $result[$index] = $replaceSubstring(
                $value,
                $replaceAt($position),
                $offset is int ? $offset : ($offsets[$position] ?? 0),
                $length is null || $length is int
                    ? $length
                    : ($lengths[$position] ?? null),
            );
            $position++;
        }
        return $result;
    }

    // Swap multiple keywords in a string with other keywords.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function swap(dict<string, string> $map, string $subject): string {
        return \strtr($subject, $map) as string;
    }

    // Take the first or last {$limit} characters of a string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function take(string $string, int $limit): string {
        if ($limit < 0) return self::substr($string, $limit);
        return self::substr($string, 0, $limit);
    }

    // Convert the given string to Base64 encoding.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function toBase64(string $string): string {
        return \base64_encode($string);
    }

    // Decode the given Base64 encoded string, or null (Laravel's false)
    // when strict decoding fails.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function fromBase64(
        string $string,
        /* HAKANA_IGNORE[UnusedParameter] Passed to base64_decode. */
        bool $strict = false,
    ): ?string {
        $decoded = \base64_decode($string, $strict);
        return $decoded is string ? $decoded : null;
    }

    // Make a string's first character lowercase (PHP 8.4's mb_lcfirst).
    public static function lcfirst(string $string): string {
        return
            self::lower(self::substr($string, 0, 1)).self::substr($string, 1);
    }

    // Make a string's first character uppercase (PHP 8.4's mb_ucfirst,
    // which title-cases it).
    public static function ucfirst(string $string): string {
        return
            self::title(self::substr($string, 0, 1)).self::substr($string, 1);
    }

    // Capitalize the first character of each word in a string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function ucwords(
        string $string,
        string $separators = " \t\r\n\f\v",
    ): string {
        return self::pregReplaceCallback(
            '/(^|['.self::quote($separators, '/').'])(\p{Ll})/u',
            $matches ==> ($matches[1] ?? '').self::upper($matches[2] ?? ''),
            $string,
        ) as string;
    }

    // Split a string into pieces by uppercase characters.
    public static function ucsplit(string $string): vec<string> {
        return self::split('/(?=\p{Lu})/u', $string, \PREG_SPLIT_NO_EMPTY);
    }

    // Get the number of words a string contains.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function wordCount(
        string $string,
        ?string $characters = null,
    ): int {
        return \str_word_count($string, 0, $characters ?? '') as int;
    }

    // Wrap a string to a given number of characters.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function wordWrap(
        string $string,
        int $characters = 75,
        string $break = "\n",
        bool $cutLongWords = false,
    ): string {
        if (self::isAscii($string) || $break === '')
            return
                (string)\wordwrap($string, $characters, $break, $cutLongWords);

        // Wrap a skeleton with each multi-byte character as one \x1A byte,
        // then put the characters back.
        $replaced = new Ref(vec[]);
        $skeleton = self::pregReplaceCallback(
            '/[\x80-\xFF][\x80-\xBF]*|\x1A/',
            $match ==> {
                $replaced->value[] = $match[0] ?? '';
                return "\x1A";
            },
            $string,
        ) as string;

        $breakToken = "\0";
        while (Str\contains($skeleton, $breakToken))
            $breakToken .= "\0";

        $index = new Ref(0);
        $wrapped = (string)\wordwrap(
            $skeleton,
            $characters,
            $breakToken,
            $cutLongWords,
        );
        return Str\join(
            Vec\map(
                Str\split($wrapped, $breakToken),
                $segment ==> self::pregReplaceCallback(
                    '/\x1A/',
                    $_ ==> {
                        $character = $replaced->value[$index->value];
                        $index->value++;
                        return $character;
                    },
                    $segment,
                ) as string,
            ),
            $break,
        );
    }

    // Remove all strings from the casing caches.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function flushCache(): void {
        self::$snakeCache = dict[];
        self::$camelCache = dict[];
        self::$studlyCache = dict[];
    }

    // Return all factory functions to their default state.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function resetFactoryState(): void {
        self::createRandomStringsNormally();
        self::createUuidsNormally();
        self::createUlidsNormally();
    }

    // A needle or pattern argument as the strings to try.
    private static function values(
        StringOrIterable $values,
    ): Traversable<string> {
        return $values is string ? vec[$values] : $values;
    }

    private static function stringOrList(
        StringOrIterable $value,
    ): StringOrList {
        return $value is string ? $value : vec($value);
    }

    // str_replace, for its array forms.
    private static function strReplace(
        StringOrList $search,
        StringOrList $replace,
        string $subject,
    ): string {
        /* HAKANA_IGNORE[PHPStandardLibrary] The array forms. */
        $replaced = \str_replace($search, $replace, $subject);
        return (string)$replaced;
    }

    // str_ireplace, for its array forms.
    private static function strIreplace(
        StringOrList $search,
        StringOrList $replace,
        string $subject,
    ): string {
        /* HAKANA_IGNORE[PHPStandardLibrary] The array forms. */
        $replaced = \str_ireplace($search, $replace, $subject);
        return (string)$replaced;
    }

    // An int, or the number of items in an array or Countable.
    private static function countOf(PluralCount $count): int {
        if ($count is int) return $count;
        if ($count is \Countable) return $count->count();
        return C\count($count);
    }

    private static function quote(
        string $value,
        /* HAKANA_IGNORE[UnusedParameter] Passed to preg_quote. */
        ?string $delimiter = null,
    ): string {
        return \preg_quote($value, $delimiter) as string;
    }

    private static function pregMatches(
        string $pattern,
        string $subject,
    ): bool {
        /* HAKANA_IGNORE[NonLiteralRegex] Patterns built as Laravel builds them. */
        return \preg_match($pattern, $subject) === 1;
    }

    // The first match's groups, or null when there is none.
    private static function pregMatch(
        string $pattern,
        string $subject,
    ): ?dict<arraykey, string> {
        $matches = null;
        /* HAKANA_IGNORE[NonLiteralRegex] Patterns built as Laravel builds them. */
        if (\preg_match_with_matches($pattern, $subject, inout $matches) !== 1)
            return null;
        return Dict\map(
            $matches as KeyedContainer<_, _>,
            $match ==> $match as string,
        );
    }

    // preg_replace, which returns null on an error such as invalid UTF-8.
    private static function pregReplace(
        string $pattern,
        string $replacement,
        string $subject,
    ): ?string {
        /* HAKANA_IGNORE[NonLiteralRegex] Patterns built as Laravel builds them. */
        return \preg_replace($pattern, $replacement, $subject) as ?string;
    }

    private static function toAscii(
        string $value,
        ?string $language,
        string $unknown,
    ): string {
        if ($value === '') return '';
        $map = $language is null
            ? null
            : self::ASCII_LANGUAGE_MAPS[$language] ?? null;
        if ($map is nonnull) $value = Str\replace_every($value, $map);
        $value = Str\replace_every($value, self::ASCII_ENCLOSED_NUMBERS);
        $transliterator = self::$transliterator;
        if ($transliterator is null) {
            $transliterator =
                \Transliterator::create('NFKC; Any-Latin; Latin-ASCII');
            self::$transliterator = $transliterator;
        }
        $transliterated = $transliterator?->transliterate($value);
        if ($transliterated is string) $value = $transliterated;
        return self::pregReplaceCallback(
            '/[^\x00-\x7F]/u',
            $_ ==> $unknown,
            $value,
        ) ??
            '';
    }

    private static function pregReplaceCallback(
        string $pattern,
        (function(dict<arraykey, string>): string) $callback,
        string $subject,
    ): ?string {
        $count = null;
        /* HAKANA_IGNORE[NonLiteralRegex] Patterns built as Laravel builds them. */
        return \preg_replace_callback(
            $pattern,
            $callback,
            $subject,
            -1,
            /* HAKANA_IGNORE[UnusedInoutAssignment] The count is not wanted. */
            inout $count,
        ) as ?string;
    }

    private static function split(
        string $pattern,
        string $subject,
        /* HAKANA_IGNORE[UnusedParameter] Passed to preg_split. */
        int $flags = 0,
    ): vec<string> {
        /* HAKANA_IGNORE[NonLiteralRegex] Patterns built as Laravel builds them. */
        $parts = \preg_split($pattern, $subject, -1, $flags);
        return Vec\map($parts as Traversable<_>, $part ==> $part as string);
    }
}
