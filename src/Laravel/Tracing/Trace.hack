namespace Laravel\Tracing;

use namespace HH\Lib\{Regex, SecureRandom, Str};
final class Trace {
    public string $id;
    public bool $sampled;
    public ?string $parent = null;
    public vec<dict<string, mixed>> $spans = vec[];

    public function __construct(string $incoming, float $rate) {
        invariant(
            $rate >= 0.0 && $rate <= 1.0,
            'Trace sample rate must be between 0 and 1',
        );
        if (
            Regex\matches(
                $incoming,
                re'/^00-[0-9a-f]{32}-[0-9a-f]{16}-[0-9a-f]{2}$/D',
            )
        ) {
            $parts = Str\split($incoming, '-');
            if (
                $parts[1] !== Str\repeat('0', 32) &&
                $parts[2] !== Str\repeat('0', 16)
            ) {
                $this->id = $parts[1];
                $this->parent = $parts[2];
                $this->sampled = ((int)\hexdec($parts[3]) & 1) === 1;
                return;
            }
        }
        $this->id = \bin2hex(SecureRandom\string(16)) as string;
        $this->sampled =
            (int)\hexdec(Str\slice($this->id, 0, 8)) < $rate * 4294967296.0;
    }
}
