namespace Hacklar\Test\Laravel\Session;

use type HackCompat\Session\SessionHandlerInterface;

// Laravel's session store tests mock SessionHandlerInterface. This handler
// returns the data a test sets, fails on a read the test did not expect,
// and records writes and destroys for the test to check.
final class SessionTestHandler implements SessionHandlerInterface {
    use \HackCompat\Session\SessionHandlerLifecycle;

    public ?string $readData = null;
    public vec<string> $reads = vec[];
    public vec<(string, string)> $writes = vec[];
    public vec<string> $destroyed = vec[];

    public async function read(string $sessionId): Awaitable<string> {
        $data = $this->readData;
        invariant($data is nonnull, 'Unexpected read(%s)', $sessionId);
        $this->reads[] = $sessionId;
        return $data;
    }

    public async function write(
        string $sessionId,
        string $data,
    ): Awaitable<bool> {
        $this->writes[] = tuple($sessionId, $data);
        return true;
    }

    public async function destroy(string $sessionId): Awaitable<bool> {
        $this->destroyed[] = $sessionId;
        return true;
    }

    public async function gc(int $_lifetime): Awaitable<int> {
        return 0;
    }
}

// Laravel's encrypted store test mocks the encrypter to return its input;
// this one does the same and records the calls.
final class SessionTestEncrypter
    implements \Illuminate\Contracts\Encryption\Encrypter {
    public vec<string> $encrypted = vec[];
    public vec<string> $decrypted = vec[];

    public function encrypt(mixed $value, bool $_serialize = true): string {
        $plaintext = $value as string;
        $this->encrypted[] = $plaintext;
        return $plaintext;
    }

    public function decrypt(string $payload, bool $_unserialize = true): mixed {
        $this->decrypted[] = $payload;
        return $payload;
    }

    public function getKey(): string {
        return 'key';
    }

    public function getAllKeys(): vec<string> {
        return vec['key'];
    }

    public function getPreviousKeys(): vec<string> {
        return vec[];
    }
}
