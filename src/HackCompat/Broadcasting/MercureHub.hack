namespace HackCompat\Broadcasting;

use namespace HH\Lib\{Str, Vec};

/**
 * Symfony Mercure's Hub: publishes updates to the hub over HTTP (a form
 * POST with the publisher's JWT as a bearer token) and carries the
 * subscriber token factory, public URL and cookie name used to authorize
 * subscribers. Throws MercureException when the update cannot be sent or
 * the hub rejects it.
 * [Mercure protocol](https://mercure.rocks/spec#publication)
 */
final class MercureHub {
    public function __construct(
        private string $url,
        private MercureTokenProvider $jwtProvider,
        private ?MercureTokenFactory $jwtFactory = null,
        private ?string $publicUrl = null,
        private ?\Hacklar\HttpClient $client = null,
        private ?string $cookieName = null,
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Symfony Mercure API. */
    public function getUrl(): string {
        return $this->url;
    }

    public function getPublicUrl(): string {
        return $this->publicUrl ?? $this->url;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Symfony Mercure API. */
    public function getProvider(): MercureTokenProvider {
        return $this->jwtProvider;
    }

    public function getFactory(): ?MercureTokenFactory {
        return $this->jwtFactory;
    }

    public function getCookieName(): string {
        return $this->cookieName ?? 'mercureAuthorization';
    }

    // Publish the update; returns the ID the hub assigned it.
    /* HAKANA_IGNORE[UnusedReturnValue] Symfony Mercure API. */
    public async function publish(MercureUpdate $update): Awaitable<string> {
        $fields = Vec\map(
            $update->getTopics(),
            $topic ==> 'topic='.\rawurlencode($topic),
        );
        $fields[] = 'data='.\rawurlencode($update->getData());
        if ($update->isPrivate()) $fields[] = 'private=on';
        $client = $this->client ?? new \Hacklar\CurlClient();
        try {
            $reply = await $client->request(
                'POST',
                $this->url,
                dict[
                    'Authorization' => 'Bearer '.$this->jwtProvider->getJwt(),
                    'Content-Type' => 'application/x-www-form-urlencoded',
                ],
                Str\join($fields, '&'),
            );
        } catch (\Exception $e) {
            throw new MercureException('Failed to send an update.', 0, $e);
        }
        if ($reply['status'] < 200 || $reply['status'] >= 300)
            throw new MercureException(
                'Failed to send an update: the hub returned HTTP '.
                (string)$reply['status'],
                $reply['status'],
            );
        return $reply['body'];
    }
}
