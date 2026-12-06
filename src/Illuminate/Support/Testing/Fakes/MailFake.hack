namespace Illuminate\Support\Testing\Fakes;

use namespace Hacklar;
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
}
