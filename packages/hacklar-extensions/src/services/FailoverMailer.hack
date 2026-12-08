namespace Hacklar;

use namespace HH\Lib\C;

final class FailoverMailer extends \Hacklar\MessageMailer {
    public function __construct(private vec<\Hacklar\Mailer> $mailers) {
        invariant(!C\is_empty($mailers), 'At least one transport is required');
    }
    <<__Override>>
    public async function deliver(
        \Hacklar\MailMessage $message,
    ): Awaitable<void> {
        foreach ($this->mailers as $i => $mailer) {
            try {
                await $mailer->deliver($message);
                return;
            } catch (\Exception $failure) {
                if ($i + 1 === C\count($this->mailers)) throw $failure;
            }
        }
    }
}
