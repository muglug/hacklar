namespace Illuminate\Support\Testing\Fakes;

use namespace Lara;
final class MailFake implements \Lara\Mailer {
    private vec<\Lara\MailMessage> $deliveries = vec[];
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
    public async function deliver(\Lara\MailMessage $message): Awaitable<void> {
        $this->deliveries[] = $message;
    }
    public function deliveries(): vec<\Lara\MailMessage> {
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
