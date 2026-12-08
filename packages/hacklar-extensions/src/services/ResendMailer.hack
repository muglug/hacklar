namespace Hacklar;

use namespace HH\Lib\{C, Dict};

final class ResendMailer extends \Hacklar\MessageMailer {
    public function __construct(
        private \Hacklar\HttpClient $http,
        private string $key,
        private string $from,
    ) {}
    <<__Override>>
    public async function deliver(
        \Hacklar\MailMessage $message,
    ): Awaitable<void> {
        $payload = self::payload($message);
        $from = $message['from'] ?? $this->from;
        $template = $message['resend_template'] ?? null;
        if ($from !== '' || $template is null) $payload['from'] = $from;
        if ($template is nonnull) {
            unset($payload['text']);
            unset($payload['html']);
            if ($message['subject'] === '') unset($payload['subject']);
            $variables = $template['variables'] ?? dict[];
            $payload['template'] = C\is_empty($variables)
                ? dict['id' => $template['id']]
                : dict['id' => $template['id'], 'variables' => $variables];
        }
        $tags = $message['tags'] ?? dict[];
        if (C\is_empty($tags)) unset($payload['tags']);
        else
            $payload['tags'] = vec(Dict\map_with_key(
                $tags,
                ($name, $value) ==> dict['name' => $name, 'value' => $value],
            ));
        $response = await $this->http->request(
            'POST',
            'https://api.resend.com/emails',
            dict[
                'Authorization' => 'Bearer '.$this->key,
                'Content-Type' => 'application/json',
            ],
            \json_encode($payload) as string,
        );
        invariant(
            $response['status'] >= 200 && $response['status'] < 300,
            'Mail service returned HTTP %d',
            $response['status'],
        );
    }
}
