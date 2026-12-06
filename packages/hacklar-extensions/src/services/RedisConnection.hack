namespace Hacklar;

use namespace HH\Lib\{C, IO, Str};
final class RedisCommandError extends \RuntimeException {
    public function __construct(public string $reply, public bool $nested) {
        parent::__construct(
            'Redis command failed: '.Str\split($reply, ' ', 2)[0],
        );
    }
}
