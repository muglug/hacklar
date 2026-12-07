namespace Illuminate\Session;

use type Illuminate\Contracts\Encryption\{DecryptException, Encrypter};
use type Hacklar\{SessionSerialization, SessionStore};

final class EncryptedStore extends Store {
    public function __construct(
        string $name,
        SessionStore $handler,
        private Encrypter $encrypter,
        ?string $id = null,
        SessionSerialization $serialization = SessionSerialization::PHP,
        int $ttl = 7200,
    ) {
        parent::__construct($name, $handler, $id, $serialization, $ttl);
    }

    <<__Override>>
    protected function prepareForUnserialize(string $data): string {
        try {
            $contents = $this->encrypter->decrypt($data);
            return $contents is string ? $contents : '[]';
        } catch (DecryptException $_) {
            return '[]';
        }
    }

    <<__Override>>
    protected function prepareForStorage(string $data): string {
        return $this->encrypter->encrypt($data);
    }

    public function getEncrypter(): Encrypter {
        return $this->encrypter;
    }
}
