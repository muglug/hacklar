namespace App;

use namespace HH\Lib\{C, SecureRandom, Vec};
use type HackCompat\Mailer\SentMessage;

/**
 * The example app's development mail transport, registered with
 * MailManager::extend('file'): each message is written to MAIL_DIRECTORY
 * as <random>.json with its recipients, subject and bodies. A single
 * recipient's "to" is a string.
 */
final class FileTransport
    extends \HackCompat\Mailer\Transport\AbstractTransport {
    public function __construct(
        private \Illuminate\Filesystem\LocalFilesystemAdapter $disk,
    ) {}

    <<__Override>>
    protected async function doSend(SentMessage $message): Awaitable<void> {
        $email = $message->getOriginalMessage();
        $to = Vec\map($email->getTo(), $address ==> $address->getAddress());
        $payload = dict[
            'to' => C\count($to) === 1 ? $to[0] : $to,
            'subject' => $email->getSubject() ?? '',
            'text' => $email->getTextBody() ?? '',
        ];
        $html = $email->getHtmlBody();
        if ($html is nonnull) $payload['html'] = $html;
        $id = SecureRandom\string(32, '0123456789abcdef');
        await $this->disk->put($id.'.json', \json_encode($payload) as string);
    }

    <<__Override>>
    public function __toString(): string {
        return 'file';
    }
}
