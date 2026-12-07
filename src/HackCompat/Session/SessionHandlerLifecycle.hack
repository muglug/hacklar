namespace HackCompat\Session;

/**
 * PHP's session handler hooks. Session stores here are driven by the
 * session middleware, so opening and closing need no setup or teardown.
 */
trait SessionHandlerLifecycle {
    public function open(string $savePath, string $sessionName): bool {
        return true;
    }

    public function close(): bool {
        return true;
    }

    // A fresh session ID. PHP's session_create_id is not used by the
    // Store, so the ID has the Store's format.
    public function create_sid(): string {
        return \Illuminate\Support\Str::random(
            \Illuminate\Session\Store::SESSION_ID_LENGTH,
        );
    }
}
