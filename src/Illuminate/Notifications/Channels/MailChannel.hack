namespace Illuminate\Notifications\Channels;

use namespace HH\Lib\{C, Dict, Vec};
use type HackCompat\Mailer\Header\{MetadataHeader, TagHeader};
use type HackCompat\Notifications\{NotifiableEntity, NotificationMail};
use type Illuminate\Contracts\Mail\Factory as MailFactory;
use type Illuminate\Mail\Message;
use type Illuminate\Notifications\Messages\MailMessage;
use type Illuminate\Notifications\Notification;
use type Illuminate\Support\Str;

/**
 * Laravel's mail channel. There is no Markdown renderer: a MailMessage
 * without a view renders through HackCompat\Notifications\NotificationMail
 * (see MailMessage). A Mailable returned by toMail() is sent through the
 * mailer it names.
 */
final class MailChannel
    implements \HackCompat\Notifications\NotificationChannel {
    // Create a new mail channel instance.
    public function __construct(protected MailFactory $mailer) {}

    // Send the given notification.
    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        $message = $notification->toMail($notifiable);
        $route = $notifiable->routeNotificationFor('mail', $notification);
        if (!self::hasRoute($route) && !($message is \Illuminate\Mail\Mailable))
            return null;
        if ($message is \Illuminate\Mail\Mailable)
            return
                await $message->send($this->mailer->mailer($message->mailer));
        if (!($message is MailMessage))
            throw
                new \RuntimeException('Notification is missing toMail method.');
        await $this->readStorageAttachments($message);
        return await $this->mailer
            ->mailer($message->mailer)
            ->send(
                $this->buildView($message),
                Dict\merge(
                    $message->data(),
                    $this->additionalMessageData($notification),
                ),
                $this->messageBuilder($notifiable, $notification, $message),
            );
    }

    // Read the message's storage attachments into its raw attachments
    // through the container's filesystem manager.
    private async function readStorageAttachments(
        MailMessage $message,
    ): Awaitable<void> {
        if (C\is_empty($message->diskAttachments)) return;
        $storage = \Illuminate\Container\Container::getInstance()
            ->get<\Illuminate\Filesystem\FilesystemManager>();
        foreach ($message->diskAttachments as $attachment) {
            $path = $attachment['path'];
            $data = await $storage->disk($attachment['disk'])->get($path);
            if ($data is null)
                throw
                    new \Illuminate\Contracts\Filesystem\FileNotFoundException(
                        'File not found at path: '.$path,
                    );
            $message->attachData(
                $data,
                $attachment['name'],
                $attachment['options'],
            );
        }
        $message->diskAttachments = vec[];
    }

    // Get the mailer Closure for the message.
    protected function messageBuilder(
        NotifiableEntity $notifiable,
        Notification $notification,
        MailMessage $message,
    ): (function(Message): void) {
        return (Message $mailMessage): void ==> {
            $this->buildMessage(
                $mailMessage,
                $notifiable,
                $notification,
                $message,
            );
        };
    }

    // Build the notification's view.
    protected function buildView(
        MailMessage $message,
    ): \Illuminate\Contracts\Mail\MailViews {
        $view = $message->view;
        if ($view is nonnull) return $view;
        return shape(
            'html' => async (dict<string, mixed> $data): Awaitable<string> ==>
                await NotificationMail::html(
                    $message->markdown,
                    Dict\merge($data, $message->data()),
                ),
            'text' => async (dict<string, mixed> $data): Awaitable<string> ==>
                NotificationMail::text(Dict\merge($data, $message->data())),
        );
    }

    // Get additional meta-data to pass along with the view data.
    protected function additionalMessageData(
        Notification $notification,
    ): dict<string, mixed> {
        return dict[
            '__laravel_notification_id' => $notification->id,
            '__laravel_notification' => \get_class($notification),
            '__laravel_notification_queued' => $notification
                is \Illuminate\Contracts\Queue\ShouldQueue,
        ];
    }

    // Build the mail message.
    protected function buildMessage(
        Message $mailMessage,
        NotifiableEntity $notifiable,
        Notification $notification,
        MailMessage $message,
    ): void {
        $this->addressMessage(
            $mailMessage,
            $notifiable,
            $notification,
            $message,
        );
        $subject = $message->subject;
        $mailMessage->subject(
            $subject is nonnull && $subject !== ''
                ? $subject
                : Str::title(Str::snake(
                    Str::afterLast(\get_class($notification), '\\'),
                    ' ',
                )),
        );
        $this->addAttachments($mailMessage, $message);
        $priority = $message->priority;
        if ($priority is nonnull) $mailMessage->priority($priority);
        foreach ($message->tags as $tag)
            $mailMessage->getHeaders()->add(new TagHeader($tag));
        foreach ($message->metadata as $key => $value)
            $mailMessage->getHeaders()->add(new MetadataHeader($key, $value));
        $this->runCallbacks($mailMessage, $message);
    }

    // Address the mail message.
    protected function addressMessage(
        Message $mailMessage,
        NotifiableEntity $notifiable,
        Notification $notification,
        MailMessage $message,
    ): void {
        $this->addSender($mailMessage, $message);
        $mailMessage->to(
            $this->getRecipients($notifiable, $notification, $message),
        );
        foreach ($message->cc as list($address, $name))
            $mailMessage->cc($address, $name);
        foreach ($message->bcc as list($address, $name))
            $mailMessage->bcc($address, $name);
    }

    // Add the "from" and "reply to" addresses to the message.
    protected function addSender(
        Message $mailMessage,
        MailMessage $message,
    ): void {
        $from = $message->from;
        if ($from is nonnull) $mailMessage->from($from[0], $from[1]);
        foreach ($message->replyTo as list($address, $name))
            $mailMessage->replyTo($address, $name);
    }

    /**
     * Get the recipients of the given message: the notifiable's mail route,
     * an address, a list of addresses (or Mailables\Address objects), or an
     * [address => name] dict.
     */
    protected function getRecipients(
        NotifiableEntity $notifiable,
        Notification $notification,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        MailMessage $message,
    ): \Illuminate\Mail\MailAddresses {
        $route = $notifiable->routeNotificationFor('mail', $notification);
        if ($route is string) return vec[$route];
        if ($route is \Illuminate\Mail\Mailables\Address) return vec[$route];
        if ($route is vec<_>)
            return Vec\map(
                $route,
                $recipient ==> $recipient is \Illuminate\Mail\Mailables\Address
                    ? $recipient
                    : (string)($recipient as arraykey),
            );
        if ($route is dict<_, _>) {
            $recipients = dict[];
            foreach ($route as $email => $recipient) {
                if (\is_numeric($email))
                    $recipients[(string)($recipient as arraykey)] = '';
                else
                    $recipients[(string)$email] =
                        (string)($recipient as arraykey);
            }
            return $recipients;
        }
        return vec[];
    }

    // Add the attachments to the message.
    protected function addAttachments(
        Message $mailMessage,
        MailMessage $message,
    ): void {
        foreach ($message->attachments as $attachment)
            $mailMessage->attach($attachment['file'], $attachment['options']);
        foreach ($message->rawAttachments as $attachment)
            $mailMessage->attachData(
                $attachment['data'],
                $attachment['name'],
                $attachment['options'],
            );
    }

    // Run the callbacks for the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function runCallbacks(
        Message $mailMessage,
        MailMessage $message,
    ): this {
        foreach ($message->callbacks as $callback)
            $callback($mailMessage->getSymfonyMessage());
        return $this;
    }

    private static function hasRoute(mixed $route): bool {
        if ($route is null || $route === false || $route === '') return false;
        if ($route is Container<_>) return !C\is_empty($route);
        return true;
    }
}
