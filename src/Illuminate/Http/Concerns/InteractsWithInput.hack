namespace Illuminate\Http\Concerns;

use namespace HH\Lib\Str;

trait InteractsWithInput {
    public dict<string, string> $headers = dict[];
    public dict<string, string> $cookies = dict[];

    public function hasHeader(string $key): bool {
        return $this->header($key) is nonnull;
    }

    public function header(string $key, ?string $default = null): ?string {
        $name = Str\lowercase($key);
        $value = $this->headers[$name] ?? null;
        if ($value is nonnull) return $value;
        foreach ($this->headers as $stored => $value) {
            if (Str\lowercase($stored) === $name) return $value;
        }
        return $default;
    }

    public function bearerToken(): ?string {
        $header = $this->header('Authorization') ?? '';
        $position = Str\search_last(Str\lowercase($header), 'bearer ');
        if ($position is null) return null;

        $token = Str\slice($header, $position + 7);
        return Str\split($token, ',', 2)[0];
    }

    public function hasCookie(string $key): bool {
        return $this->cookie($key) is nonnull;
    }

    public function cookie(string $key, ?string $default = null): ?string {
        return $this->cookies[$key] ?? $default;
    }
}
