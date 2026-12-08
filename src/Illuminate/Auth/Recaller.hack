namespace Illuminate\Auth;

use namespace HH\Lib\{C, Str};

/**
 * Laravel's Recaller: parses the "id|token|hash" remember-me cookie value.
 * Laravel first tries to unserialize the value; cookies here are never
 * PHP-serialized, so the value is read as is. Missing segments read as
 * empty strings, where PHP would warn and return null.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class Recaller {
    public function __construct(protected string $recaller) {}

    // The user ID from the recaller.
    public function id(): string {
        return Str\split($this->recaller, '|', 3)[0];
    }

    // The "remember token" token from the recaller.
    public function token(): string {
        return Str\split($this->recaller, '|', 3)[1] ?? '';
    }

    // The password from the recaller.
    public function hash(): string {
        return Str\split($this->recaller, '|', 4)[2] ?? '';
    }

    // Whether the recaller is valid.
    public function valid(): bool {
        return $this->properString() && $this->hasAllSegments();
    }

    protected function properString(): bool {
        return Str\contains($this->recaller, '|');
    }

    protected function hasAllSegments(): bool {
        $segments = Str\split($this->recaller, '|');
        return C\count($segments) >= 3 &&
            Str\trim($segments[0]) !== '' &&
            Str\trim($segments[1]) !== '';
    }

    // The recaller's segments.
    public function segments(): vec<string> {
        return Str\split($this->recaller, '|');
    }
}
