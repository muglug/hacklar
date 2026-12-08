namespace Hacklar;

interface HttpClientTimeout {
    const int DEFAULT_SECONDS = 15;

    public function timeoutSeconds(): int;
}
