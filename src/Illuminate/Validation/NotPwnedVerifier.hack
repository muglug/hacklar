namespace Illuminate\Validation;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Contracts\Validation\{
    UncompromisedVerifier,
    UncompromisedVerifierData,
};
use type Illuminate\Http\Client\Factory;

// Laravel's Illuminate\Validation\NotPwnedVerifier: checks a value against
// the "Have I Been Pwned" range API through the HTTP client factory. Rules
// are synchronous, so the request is joined. A failed request reads as an
// empty range (the value passes), as in Laravel, and the exception is
// reported to the container's exception handler when one is bound; Hack's
// handler reports with a request, so a blank one is passed.
final class NotPwnedVerifier implements UncompromisedVerifier {
    // The number of seconds the request can run before timing out.
    protected int $timeout;

    // Create a new uncompromised verifier.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function __construct(
        protected Factory $factory,
        ?int $timeout = null,
    ) {
        $this->timeout = $timeout ?? 30;
    }

    // Verify that the given data has not been compromised in public
    // breaches.
    public function verify(UncompromisedVerifierData $data): bool {
        $value = $data['value'];
        $threshold = $data['threshold'];

        if ($value is string) {
        } else if ($value is int || $value is float) {
            $value = (string)$value;
        } else {
            return false;
        }
        if ($value === '' || $value === '0') return false;

        list($hash, $hashPrefix) = $this->getHash($value);

        return !C\any(
            $this->search($hashPrefix),
            $line ==> {
                $parts = Str\split($line, ':', 2);
                $count = Str\trim($parts[1] ?? '');
                return $hashPrefix.$parts[0] === $hash &&
                    \is_numeric($count) &&
                    (int)$count > $threshold;
            },
        );
    }

    // Get the hash and its first five characters.
    protected function getHash(string $value): (string, string) {
        /* HAKANA_IGNORE[RedundantTypeComparison] sha1() is untyped in the hhi. */
        $hash = Str\uppercase(\sha1($value) as string);

        return tuple($hash, Str\slice($hash, 0, 5));
    }

    private static function report(\Throwable $exception): void {
        if (
            \Illuminate\Container\Container::getInstance()
                ->bound<\Illuminate\Foundation\Exceptions\Handler>()
        )
            \Illuminate\Support\Facades\Exceptions::report(
                \Illuminate\Http\Request::create('/'),
                $exception,
            );
    }

    // Search by the given hash prefix and return the matching lines.
    protected function search(string $hashPrefix): vec<string> {
        $body = '';
        try {
            $response = \HH\Asio\join(
                $this->factory
                    ->withHeaders(dict['Add-Padding' => 'true'])
                    ->timeout($this->timeout)
                    ->get('https://api.pwnedpasswords.com/range/'.$hashPrefix),
            );
            if ($response->successful()) $body = $response->body();
        } catch (\Exception $e) {
            self::report($e);
        }

        return Vec\filter(
            Str\split(Str\trim($body), "\n"),
            $line ==> Str\contains($line, ':'),
        );
    }
}
