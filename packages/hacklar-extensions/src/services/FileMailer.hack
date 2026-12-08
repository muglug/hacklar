namespace Hacklar;

use namespace HH\Lib\{C, SecureRandom};

final class FileMailer extends \Hacklar\MessageMailer {
    public function __construct(
        private \Illuminate\Filesystem\LocalFilesystemAdapter $disk,
    ) {}
    <<__Override>>
    public async function deliver(
        \Hacklar\MailMessage $message,
    ): Awaitable<void> {
        $payload = self::payload($message);
        $template = $message['resend_template'] ?? null;
        if ($template is nonnull) $payload['resend_template'] = $template;
        if (C\count($message['to']) === 1) $payload['to'] = $message['to'][0];
        $id = SecureRandom\string(32, '0123456789abcdef');
        $this->disk->put($id.'.json', \json_encode($payload) as string);
    }
}
