namespace Illuminate\Support\Testing\Fakes;

use namespace Hacklar;
use namespace HH\Lib\{C, Vec};

type MailMatcher = (function(\Hacklar\MailMessage): bool);
final class MailFake implements \Hacklar\Mailer {
    private vec<\Hacklar\MailMessage> $deliveries = vec[];
    public function send(
        string $recipient,
        string $subject,
        string $text,
    ): Awaitable<void> {
        return $this->deliver(
            shape(
                'to' => vec[$recipient],
                'subject' => $subject,
                'text' => $text,
            ),
        );
    }
    public async function deliver(
        \Hacklar\MailMessage $message,
    ): Awaitable<void> {
        $this->deliveries[] = $message;
    }
    public function deliveries(): vec<\Hacklar\MailMessage> {
        return $this->deliveries;
    }
    public function messages(
    ): vec<shape('to' => string, 'subject' => string, 'text' => string)> {
        $messages = vec[];
        foreach ($this->deliveries as $message)
            foreach ($message['to'] as $to)
                $messages[] = shape(
                    'to' => $to,
                    'subject' => $message['subject'],
                    'text' => $message['text'],
                );
        return $messages;
    }

    /**
     * Laravel matches sent mail by mailable class and an optional callback.
     * Messages here are typed shapes, so the assertions take a callback
     * that selects the messages they count.
     */
    public function sent(
        ?MailMatcher $callback = null,
    ): vec<\Hacklar\MailMessage> {
        return $callback is null
            ? $this->deliveries
            : Vec\filter($this->deliveries, $callback);
    }

    public function hasSent(): bool {
        return !C\is_empty($this->deliveries);
    }

    public function assertSent(
        ?MailMatcher $callback = null,
        ?int $times = null,
    ): void {
        $count = C\count($this->sent($callback));
        if ($times is null)
            invariant($count > 0, 'The expected mail was not sent');
        else
            invariant(
                $count === $times,
                'The expected mail was sent %d times instead of %d times',
                $count,
                $times,
            );
    }

    public function assertSentTimes(
        MailMatcher $callback,
        int $times = 1,
    ): void {
        $this->assertSent($callback, $times);
    }

    public function assertSentOnce(MailMatcher $callback): void {
        $this->assertSent($callback, 1);
    }

    public function assertNotSent(MailMatcher $callback): void {
        invariant(
            C\is_empty($this->sent($callback)),
            'Unexpected mail was sent',
        );
    }

    public function assertNothingSent(): void {
        $count = C\count($this->deliveries);
        invariant($count === 0, '%d unexpected mails were sent', $count);
    }

    public function assertSentCount(int $count): void {
        $total = C\count($this->deliveries);
        invariant(
            $total === $count,
            'The total number of mails sent was %d instead of %d',
            $total,
            $count,
        );
    }

    // This fake records deliveries only; queued mail is delivered by the
    // queue worker, so outgoing mail is the sent mail.
    public function assertOutgoingCount(int $count): void {
        $this->assertSentCount($count);
    }

    public function assertNothingOutgoing(): void {
        $this->assertNothingSent();
    }

    public function assertNotOutgoing(MailMatcher $callback): void {
        $this->assertNotSent($callback);
    }
}
