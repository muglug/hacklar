namespace Laravel\Slack;

use namespace HH\Lib\Str;
final class InvalidMessageException extends \InvalidArgumentException {
    public function __construct(public vec<string> $problems) {
        parent::__construct(
            "slack: the message can't be sent: ".Str\join($problems, '; '),
        );
    }
}
