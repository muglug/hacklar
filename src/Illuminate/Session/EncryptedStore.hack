namespace Illuminate\Session;

use type Illuminate\Contracts\Encryption\{DecryptException, Encrypter};
use type HackCompat\Session\SessionHandlerInterface;
use type Hacklar\SessionSerialization;

final class EncryptedStore extends Store {
    public function __construct(
        string $name,
        SessionHandlerInterface $handler,
        protected Encrypter $encrypter,
        ?string $id = null,
        SessionSerialization $serialization = SessionSerialization::PHP,
    ) {
        parent::__construct($name, $handler, $id, $serialization);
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
