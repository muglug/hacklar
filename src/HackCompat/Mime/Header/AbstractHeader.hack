namespace HackCompat\Mime\Header;

use namespace HH\Lib\{Regex, Str};

/**
 * A MIME header line, as Symfony Mime's header classes. Bodies with
 * characters outside printable ASCII, including line breaks, are written
 * as RFC 2047 encoded words, so a value cannot start another header.
 */
abstract class AbstractHeader {
    public function __construct(private string $name) {
        if (!Regex\matches($name, re'/^[!-9;-~]+$/D')) {
            throw new \InvalidArgumentException(
                'Invalid header name ['.$name.'].',
            );
        }
    }

    public function getName(): string {
        return $this->name;
    }

    abstract public function getBodyAsString(): string;

    public function toString(): string {
        return $this->name.': '.self::encode($this->getBodyAsString());
    }

    // The body as it appears on the wire.
    public static function encode(string $value): string {
        if (Regex\matches($value, re'/^[\x20-\x7e]*$/D')) return $value;
        return '=?utf-8?B?'.\base64_encode($value).'?=';
    }

    // An RFC 5322 phrase, quoted when it holds specials.
    public static function phrase(string $value): string {
        if (!Regex\matches($value, re'/^[\x20-\x7e]*$/D'))
            return self::encode($value);
        if (Regex\matches($value, re'/^[A-Za-z0-9!#$%&\'*+\/=?^_`{|}~ -]+$/D'))
            return $value;
        return '"'.
            Str\replace_every($value, dict['\\' => '\\\\', '"' => '\\"']).
            '"';
    }
}
