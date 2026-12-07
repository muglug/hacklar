namespace Hacklar\Test\Laravel\Session;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Session\EncryptedStore;

/**
 * Port of laravel/framework tests/Session/EncryptedSessionStoreTest.php.
 *
 * The handler and encrypter doubles are SessionTestHandler and
 * SessionTestEncrypter, which return their input and record the calls
 * for the test to check. The handler's read and write are async, so
 * start and save are too.
 */
final class EncryptedSessionStoreTest extends TestCase {
    public async function testSessionIsProperlyEncrypted(): Awaitable<void> {
        $session = $this->getSession();
        $handler = $session->getHandler() as SessionTestHandler;
        $encrypter = $session->getEncrypter() as SessionTestEncrypter;
        $handler->readData = \serialize(dict[]);
        await $session->start();
        self::assertSame(vec[\serialize(dict[])], $encrypter->decrypted);
        $session->put('foo', 'bar');
        $session->flash('baz', 'boom');
        $session->now('qux', 'norf');
        $serialized = \serialize(dict[
            '_token' => $session->token(),
            'foo' => 'bar',
            'baz' => 'boom',
            '_flash' => dict[
                'new' => vec[],
                'old' => vec['baz'],
            ],
        ]);
        await $session->save();

        self::assertSame(vec[$serialized], $encrypter->encrypted);
        self::assertSame(
            vec[tuple($this->getSessionId(), $serialized)],
            $handler->writes,
        );
        self::assertFalse($session->isStarted());
    }

    public function getSession(): EncryptedStore {
        return new EncryptedStore(
            $this->getSessionName(),
            new SessionTestHandler(),
            new SessionTestEncrypter(),
            $this->getSessionId(),
        );
    }

    public function getSessionId(): string {
        return 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    }

    public function getSessionName(): string {
        return 'name';
    }
}

<<__EntryPoint>>
async function laravel_session_encrypted_session_store_test(): Awaitable<void> {
    await (new EncryptedSessionStoreTest())->run();
}
