namespace Illuminate\Session;

use namespace HH\Lib\SecureRandom;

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

    // A fresh session id in the format the session middleware accepts.
    public function create_sid(): string {
        return \bin2hex(SecureRandom\string(32)) as string;
    }
}
