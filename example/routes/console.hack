namespace App\Routes;

use type Hacklar\Console\Application;
use type Hacklar\Container\Container;
use type Hacklar\Encryption\Encrypter;
use type Hacklar\EncryptionConfig;

function console(Application $console, Container $_services): void {
    $console->interactive('key:generate', 0, 0, async ($_, $io) ==> {
        await $io->out(
            'base64:'.
            \base64_encode(
                Encrypter::generateKey(EncryptionConfig::configuredCipher()),
            ).
            "\n",
        );
    });
}
