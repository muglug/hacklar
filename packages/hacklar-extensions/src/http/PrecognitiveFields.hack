namespace Hacklar;

use namespace HH\Lib\{C, Str};

final class PrecognitiveFields {
    private vec<string> $patterns = vec[];

    public function __construct(string $header) {
        if ($header === '') return;
        foreach (Str\split($header, ',') as $field) {
            $literal = (string)\preg_quote($field, '/');
            $this->patterns[] =
                '/^'.Str\replace($literal, '\\*', '[^.]+').'$/D';
        }
    }

    public function includes(string $attribute): bool {
        return C\any(
            $this->patterns,
            $pattern ==> \preg_match($pattern, $attribute) === 1,
        );
    }
}
