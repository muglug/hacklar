namespace Laravel\Slack;

use namespace HH\Lib\C;
// Slack refused a message, an answer or an installation.
final class RejectedException extends \RuntimeException {
    public function __construct(
        string $message,
        public int $status,
        public string $slackCode = '',
    ) {
        parent::__construct($message);
    }

    // Whether retrying can't help. Rate limits and Slack's own failures are
    // worth retrying.
    public function permanent(): bool {
        if ($this->slackCode !== '')
            return !C\contains(
                vec[
                    'ratelimited',
                    'rate_limited',
                    'internal_error',
                    'fatal_error',
                    'service_unavailable',
                    'request_timeout',
                ],
                $this->slackCode,
            );
        return $this->status >= 400 &&
            $this->status < 500 &&
            $this->status !== 408 &&
            $this->status !== 409 &&
            $this->status !== 429;
    }
}
