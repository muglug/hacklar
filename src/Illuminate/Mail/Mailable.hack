namespace Illuminate\Mail;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HackCompat\Mailer\Header\{MetadataHeader, TagHeader};
use type HackCompat\Mime\{DataPart, Email};
use type Illuminate\Contracts\Bus\QueueingDispatcher;
use type Illuminate\Contracts\Mail\{
    Attachable,
    Mailable as MailableContract,
    Mailer as MailerContract,
    MailView,
    MailViews,
};
use type Illuminate\Mail\Mailables\{Content, Envelope, Headers};
use type Illuminate\Mail\Transport\ArrayTransport;

type MailableRecipient = shape('name' => ?string, 'address' => string);
type MailableFileAttachment = shape(
    'file' => string,
    'options' => AttachmentOptions,
);
type MailableRawAttachment = shape(
    'data' => string,
    'name' => string,
    'options' => AttachmentOptions,
);
type MailableDiskAttachment = shape(
    'disk' => ?string,
    'path' => string,
    'name' => string,
    'options' => AttachmentOptions,
);
type MailableCallback = (function(Email): void);

// attachMany() entries: a file, or a file with its options.
case type MailableAttachment = string
    | Attachable
    | (string, AttachmentOptions);

// metadata() takes one key and its value or a dict of metadata.
case type MetadataKey = string | dict<string, arraykey>;

// A part a queued mailable carries: base64 data and how it is attached.
type QueuedMailablePart = shape(
    'data' => string,
    'name' => ?string,
    'type' => string,
    'inline' => bool,
    'cid' => ?string,
);

/**
 * A mailable prepared for the queue: the addresses and attachment
 * references, the rendered bodies, and what its message callbacks set
 * (headers, priority and parts). Binary data is base64.
 */
type QueuedMailable = shape(
    'class' => string,
    'mailer' => ?string,
    'locale' => ?string,
    'from' => vec<MailableRecipient>,
    'to' => vec<MailableRecipient>,
    'cc' => vec<MailableRecipient>,
    'bcc' => vec<MailableRecipient>,
    'replyTo' => vec<MailableRecipient>,
    'subject' => string,
    'html' => ?string,
    'text' => ?string,
    'attachments' => vec<MailableFileAttachment>,
    'rawAttachments' => vec<MailableRawAttachment>,
    'diskAttachments' => vec<MailableDiskAttachment>,
    'tags' => vec<string>,
    'metadata' => dict<string, arraykey>,
    'headers' => vec<(string, string)>,
    'priority' => ?int,
    'parts' => vec<QueuedMailablePart>,
);

/**
 * Laravel's mailable. Hack differences:
 * - envelope(), content(), attachments(), headers() and build() are
 *   overridable methods returning null or nothing by default, instead of
 *   methods Laravel looks for with method_exists. build() is async.
 * - Views are MailView callbacks (see Contracts\Mail\Mailer), so view(),
 *   text() and Content take callbacks; markdown views are not ported.
 * - Rendering, sending and the assert* helpers are asynchronous.
 * - Public properties of subclasses are not added to the view data (that
 *   needs reflection); use with(), Content::with() or override
 *   buildViewData(). The with*() magic methods and macros are not ported.
 * - send() takes a mailer; to send through a manager pass
 *   $manager->mailer($mailable->mailer).
 * - Queueing pushes a SendQueuedMailable job that carries the prepared
 *   mailable (see prepareForQueue()) rather than the serialized object, so
 *   the worker sends a plain Mailable with the same content. Storage
 *   attachments are read by the worker. queue() and later() take the bus
 *   dispatcher.
 * - Locales are recorded but not applied: there is no localized view
 *   rendering.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's mailable. */
class Mailable implements MailableContract {
    use \Illuminate\Support\Traits\Conditionable;
    use \Illuminate\Support\Traits\Tappable;
    use \Illuminate\Support\Traits\Localizable;

    // The locale of the message.
    public ?string $locale = null;

    // The person the message is from.
    public vec<MailableRecipient> $from = vec[];

    // The "to" recipients of the message.
    public vec<MailableRecipient> $to = vec[];

    // The "cc" recipients of the message.
    public vec<MailableRecipient> $cc = vec[];

    // The "bcc" recipients of the message.
    public vec<MailableRecipient> $bcc = vec[];

    // The "reply to" recipients of the message.
    public vec<MailableRecipient> $replyTo = vec[];

    // The subject of the message.
    public ?string $subject = null;

    // The HTML to use for the message.
    protected ?string $html = null;

    // The view to use for the message.
    public ?MailView $view = null;

    // The plain text view to use for the message.
    public ?MailView $textView = null;

    // The view data for the message.
    public dict<string, mixed> $viewData = dict[];

    // The attachments for the message.
    public vec<MailableFileAttachment> $attachments = vec[];

    // The raw attachments for the message.
    public vec<MailableRawAttachment> $rawAttachments = vec[];

    // The attachments from a storage disk.
    public vec<MailableDiskAttachment> $diskAttachments = vec[];

    // The tags for the message.
    protected vec<string> $tags = vec[];

    // The metadata for the message.
    protected dict<string, arraykey> $metadata = dict[];

    // The callbacks for the message.
    public vec<MailableCallback> $callbacks = vec[];

    // The name of the mailer that should send the message.
    public ?string $mailer = null;

    // The name of the connection the job should be sent to.
    public ?string $connection = null;

    // The name of the queue the job should be sent to.
    public ?string $queue = null;

    // The number of seconds before the job should be made available.
    public ?int $delay = null;

    // The rendered mailable views for testing / assertions.
    protected ?(string, string) $assertionableRenderStrings = null;

    // The callback that should be invoked while building the view data.
    public static ?(function(Mailable): dict<string, mixed>) $viewDataCallback =
        null;

    // The storage attachments read for the message being sent.
    private vec<MailableRawAttachment> $storageData = vec[];

    // Send the message using the given mailer.
    public async function send(
        MailerContract $mailer,
    ): Awaitable<?SentMessage> {
        return await $this->withLocaleAsync(
            $this->locale,
            async () ==> {
                await $this->prepareMailableForDelivery();
                $this->storageData = await $this->readDiskAttachments();
                return await $mailer->send(
                    $this->buildView(),
                    $this->buildViewData(),
                    $message ==> {
                        $this->buildFrom($message)
                            ->buildRecipients($message)
                            ->buildSubject($message)
                            ->buildTags($message)
                            ->buildMetadata($message)
                            ->runCallbacks($message)
                            ->buildAttachments($message);
                    },
                );
            },
        );
    }

    // Queue the message for sending; returns the job ID.
    public async function queue(QueueingDispatcher $queue): Awaitable<string> {
        $delay = $this->delay;
        if ($delay is nonnull) return await $this->later($delay, $queue);
        $job = $this->newQueuedJob();
        return await $queue->dispatchToQueue(await $job->toQueuedCommand());
    }

    // Deliver the queued message after $delay seconds.
    public async function later(
        int $delay,
        QueueingDispatcher $queue,
    ): Awaitable<string> {
        $job = $this->newQueuedJob();
        $job->delay = $delay;
        return await $queue->dispatchToQueue(await $job->toQueuedCommand());
    }

    // Make the queued mailable job instance.
    protected function newQueuedJob(): SendQueuedMailable {
        return new SendQueuedMailable($this);
    }

    // Render the mailable into a view.
    public async function render(): Awaitable<string> {
        return await $this->withLocaleAsync(
            $this->locale,
            async () ==> {
                await $this->prepareMailableForDelivery();
                return await self::renderer()->render(
                    $this->buildView(),
                    $this->buildViewData(),
                );
            },
        );
    }

    // Laravel renders with the application's mailer; rendering only uses
    // a fresh message, so any mailer does.
    private static function renderer(): Mailer {
        return new Mailer('render', new ArrayTransport());
    }

    // Build the view for the message.
    protected function buildView(): MailViews {
        $html = $this->html;
        $views = shape();
        if ($html is nonnull) {
            $views['html'] = async $_ ==> $html;
            $text = $this->textView;
            if ($text is nonnull) $views['text'] = $text;
            return $views;
        }
        $view = $this->view;
        if ($view is nonnull) $views['html'] = $view;
        $text = $this->textView;
        if ($text is nonnull) $views['text'] = $text;
        return $views;
    }

    // Build the view data for the message.
    public function buildViewData(): dict<string, mixed> {
        $data = $this->viewData;
        $callback = static::$viewDataCallback;
        if ($callback is nonnull) $data = Dict\merge($data, $callback($this));
        return Dict\merge($data, $this->additionalMessageData());
    }

    // Get additional meta-data to pass along with the view data.
    protected function additionalMessageData(): dict<string, mixed> {
        return dict['__laravel_mailable' => static::class];
    }

    // Add the sender to the message.
    protected function buildFrom(Message $message): this {
        $from = C\first($this->from);
        if ($from is nonnull) $message->from($from['address'], $from['name']);
        return $this;
    }

    // Add all of the recipients to the message.
    protected function buildRecipients(Message $message): this {
        foreach ($this->to as $recipient)
            $message->to($recipient['address'], $recipient['name']);
        foreach ($this->cc as $recipient)
            $message->cc($recipient['address'], $recipient['name']);
        foreach ($this->bcc as $recipient)
            $message->bcc($recipient['address'], $recipient['name']);
        foreach ($this->replyTo as $recipient)
            $message->replyTo($recipient['address'], $recipient['name']);
        return $this;
    }

    // Set the subject for the message.
    protected function buildSubject(Message $message): this {
        $message->subject($this->subjectOrDefault());
        return $this;
    }

    private function subjectOrDefault(): string {
        $subject = $this->subject;
        if ($subject is nonnull && $subject !== '') return $subject;
        $basename = C\lastx(Str\split(\get_class($this), '\\'));
        return \Illuminate\Support\Str::title(
            \Illuminate\Support\Str::snake($basename, ' '),
        );
    }

    // Add all of the attachments to the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    protected function buildAttachments(Message $message): this {
        foreach ($this->attachments as $attachment)
            $message->attach($attachment['file'], $attachment['options']);
        foreach ($this->rawAttachments as $attachment)
            $message->attachData(
                $attachment['data'],
                $attachment['name'],
                $attachment['options'],
            );
        $this->buildDiskAttachments($message);
        return $this;
    }

    // Add all of the disk attachments to the message, as read for this
    // send by readDiskAttachments().
    protected function buildDiskAttachments(Message $message): void {
        foreach ($this->storageData as $attachment)
            $message->attachData(
                $attachment['data'],
                $attachment['name'],
                $attachment['options'],
            );
    }

    // Read the storage attachments through the container's filesystem
    // manager, with the stored MIME type unless the options give one.
    private async function readDiskAttachments(
    ): Awaitable<vec<MailableRawAttachment>> {
        if (C\is_empty($this->diskAttachments)) return vec[];
        $storage = \Illuminate\Container\Container::getInstance()
            ->get<\Illuminate\Filesystem\FilesystemManager>();
        $read = vec[];
        foreach ($this->diskAttachments as $attachment) {
            $disk = $storage->disk($attachment['disk']);
            $path = $attachment['path'];
            $data = await $disk->read($path);
            if ($data is null) {
                throw
                    new \Illuminate\Contracts\Filesystem\FileNotFoundException(
                        'File not found at path: '.$path,
                    );
            }
            $options = $attachment['options'];
            if (($options['mime'] ?? null) is null) {
                $metadata = await $disk->stat($path);
                $type = $metadata is null
                    ? ''
                    : Str\trim(Str\split($metadata['type'], ';', 2)[0]);
                $options['mime'] = $type === '' ? null : $type;
            }
            $read[] = shape(
                'data' => $data,
                'name' => $attachment['name'],
                'options' => $options,
            );
        }
        return $read;
    }

    // Add all defined tags to the message.
    protected function buildTags(Message $message): this {
        foreach ($this->tags as $tag)
            $message->getHeaders()->add(new TagHeader($tag));
        return $this;
    }

    // Add all defined metadata to the message.
    protected function buildMetadata(Message $message): this {
        foreach ($this->metadata as $key => $value)
            $message->getHeaders()
                ->add(new MetadataHeader($key, (string)$value));
        return $this;
    }

    // Apply the callback's message changes.
    protected function runCallbacks(Message $message): this {
        foreach ($this->callbacks as $callback)
            $callback($message->getSymfonyMessage());
        return $this;
    }

    // Set the locale of the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function locale(?string $locale): this {
        $this->locale = $locale;
        return $this;
    }

    // Set the priority of this message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function priority(int $level = 3): this {
        $this->callbacks[] = (Email $message) ==> {
            $message->priority($level);
        };
        return $this;
    }

    // Set the sender of the message.
    public function from(MailAddresses $address, ?string $name = null): this {
        return $this->setAddress($address, $name, 'from');
    }

    // Determine if the given recipient is set on the mailable.
    public function hasFrom(
        MailAddresses $address,
        ?string $name = null,
    ): bool {
        return $this->hasRecipient($address, $name, 'from');
    }

    // Set the recipients of the message.
    public function to(MailAddresses $address, ?string $name = null): this {
        return $this->setAddress($address, $name, 'to');
    }

    // Determine if the given recipient is set on the mailable.
    public function hasTo(MailAddresses $address, ?string $name = null): bool {
        return $this->hasRecipient($address, $name, 'to');
    }

    // Set the recipients of the message.
    public function cc(MailAddresses $address, ?string $name = null): this {
        return $this->setAddress($address, $name, 'cc');
    }

    // Determine if the given recipient is set on the mailable.
    public function hasCc(MailAddresses $address, ?string $name = null): bool {
        return $this->hasRecipient($address, $name, 'cc');
    }

    // Set the recipients of the message.
    public function bcc(MailAddresses $address, ?string $name = null): this {
        return $this->setAddress($address, $name, 'bcc');
    }

    // Determine if the given recipient is set on the mailable.
    public function hasBcc(MailAddresses $address, ?string $name = null): bool {
        return $this->hasRecipient($address, $name, 'bcc');
    }

    // Set the "reply to" address of the message.
    public function replyTo(
        MailAddresses $address,
        ?string $name = null,
    ): this {
        return $this->setAddress($address, $name, 'replyTo');
    }

    // Determine if the given replyTo is set on the mailable.
    public function hasReplyTo(
        MailAddresses $address,
        ?string $name = null,
    ): bool {
        return $this->hasRecipient($address, $name, 'replyTo');
    }

    // Set the recipients of the message. The last entry for an address
    // wins, as in Laravel.
    protected function setAddress(
        MailAddresses $address,
        ?string $name = null,
        string $property = 'to',
    ): this {
        if (self::isEmpty($address)) return $this;
        $recipients = $this->recipients($property);
        foreach ($this->addressesToArray($address, $name) as $recipient)
            $recipients[] = $this->normalizeRecipient($recipient);
        $seen = keyset[];
        $unique = vec[];
        foreach (Vec\reverse($recipients) as $recipient) {
            if (C\contains_key($seen, $recipient['address'])) continue;
            $seen[] = $recipient['address'];
            $unique[] = $recipient;
        }
        $unique = Vec\reverse($unique);
        switch ($property) {
            case 'from':
                $this->from = $unique;
                break;
            case 'to':
                $this->to = $unique;
                break;
            case 'cc':
                $this->cc = $unique;
                break;
            case 'bcc':
                $this->bcc = $unique;
                break;
            default:
                $this->replyTo = $unique;
        }
        return $this;
    }

    private function recipients(string $property): vec<MailableRecipient> {
        switch ($property) {
            case 'from':
                return $this->from;
            case 'to':
                return $this->to;
            case 'cc':
                return $this->cc;
            case 'bcc':
                return $this->bcc;
            default:
                return $this->replyTo;
        }
    }

    private static function isEmpty(MailAddresses $address): bool {
        return $address === '' || $address === vec[] || $address === dict[];
    }

    // Convert the given recipient arguments to an array.
    protected function addressesToArray(
        MailAddresses $address,
        ?string $name,
    ): vec<MailAddress> {
        if ($address is vec<_>) return $address;
        if ($address is dict<_, _>) {
            $list = vec[];
            foreach ($address as $email => $label)
                $list[] = shape('email' => $email, 'name' => $label);
            return $list;
        }
        if ($address is string && $name is nonnull)
            return vec[shape('name' => $name, 'email' => $address)];
        return vec[$address];
    }

    // Convert the given recipient into a name and address.
    protected function normalizeRecipient(
        MailAddress $recipient,
    ): MailableRecipient {
        if ($recipient is string)
            return shape('name' => null, 'address' => $recipient);
        if ($recipient is \HackCompat\Mime\Address) {
            $label = $recipient->getName();
            return shape(
                'name' => $label === '' ? null : $label,
                'address' => $recipient->getAddress(),
            );
        }
        if ($recipient is Mailables\Address)
            return shape(
                'name' => $recipient->name,
                'address' => $recipient->address,
            );
        return shape(
            'name' => $recipient['name'] ?? null,
            'address' => $recipient['email'],
        );
    }

    // Determine if the given recipient is set on the mailable.
    protected function hasRecipient(
        MailAddresses $address,
        ?string $name = null,
        string $property = 'to',
    ): bool {
        if (self::isEmpty($address)) return false;
        $first = C\first($this->addressesToArray($address, $name));
        if ($first is null) return false;
        $expected = $this->normalizeRecipient($first);
        if (
            $this->hasEnvelopeRecipient(
                $expected['address'],
                $expected['name'],
                $property,
            )
        ) return true;
        return C\any(
            $this->recipients($property),
            $actual ==> $expected['name'] is null
                ? $actual['address'] === $expected['address']
                : $actual === $expected,
        );
    }

    // Determine if the mailable "envelope" method defines a recipient.
    private function hasEnvelopeRecipient(
        string $address,
        ?string $name,
        string $property,
    ): bool {
        $envelope = $this->envelope();
        if ($envelope is null) return false;
        switch ($property) {
            case 'from':
                return $envelope->isFrom($address, $name);
            case 'to':
                return $envelope->hasTo($address, $name);
            case 'cc':
                return $envelope->hasCc($address, $name);
            case 'bcc':
                return $envelope->hasBcc($address, $name);
            default:
                return $envelope->hasReplyTo($address, $name);
        }
    }

    // Set the subject of the message.
    public function subject(string $subject): this {
        $this->subject = $subject;
        return $this;
    }

    // Determine if the mailable has the given subject.
    public function hasSubject(string $subject): bool {
        return $this->subject === $subject ||
            ($this->envelope()?->hasSubject($subject) ?? false);
    }

    // Set the view and view data for the message.
    public function view(
        MailView $view,
        dict<string, mixed> $data = dict[],
    ): this {
        $this->view = $view;
        $this->viewData = Dict\merge($this->viewData, $data);
        return $this;
    }

    // Set the rendered HTML content for the message.
    public function html(string $html): this {
        $this->html = $html;
        return $this;
    }

    // Set the plain text view for the message.
    public function text(
        MailView $textView,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $data = dict[],
    ): this {
        $this->textView = $textView;
        $this->viewData = Dict\merge($this->viewData, $data);
        return $this;
    }

    // Set the view data for the message.
    public function with(
        Mailables\ViewDataKey $key,
        mixed $value = null,
    ): this {
        if ($key is string) $this->viewData[$key] = $value;
        else $this->viewData = Dict\merge($this->viewData, $key);
        return $this;
    }

    // Attach a file to the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function attach(
        AttachmentFile $file,
        AttachmentOptions $options = shape(),
    ): this {
        if ($file is Attachable) {
            $file->toMailAttachment()->attachTo($this, $options);
            return $this;
        }
        if (!C\any($this->attachments, $a ==> $a['file'] === $file))
            $this->attachments[] =
                shape('file' => $file, 'options' => $options);
        return $this;
    }

    // Attach multiple files to the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function attachMany(vec<MailableAttachment> $files): this {
        foreach ($files as $file) {
            if ($file is string || $file is Attachable) $this->attach($file);
            else $this->attach($file[0], $file[1]);
        }
        return $this;
    }

    // Determine if the mailable has the given attachment.
    public function hasAttachment(
        AttachmentFile $file,
        AttachmentOptions $options = shape(),
    ): bool {
        if ($file is Attachable) {
            $attachment = $file->toMailAttachment();
            if ($this->hasEnvelopeAttachment($attachment, $options))
                return true;
            $as = $options['as'] ?? $attachment->as;
            $mime = $options['mime'] ?? $attachment->mime;
            return $attachment->attachWith(
                ($path, $_) ==> $this->hasPathAttachment(
                    $path,
                    shape('as' => $as, 'mime' => $mime),
                ),
                ($data, $_) ==> $as is nonnull &&
                    $this->hasAttachedData(
                        $data(),
                        $as,
                        shape('mime' => $mime),
                    ),
                ($disk, $path, $_) ==> $this->hasAttachmentFromStorageDisk(
                    $disk,
                    $path,
                    $as,
                    $mime is null ? shape() : shape('mime' => $mime),
                ),
            );
        }
        return $this->hasPathAttachment($file, $options);
    }

    private function hasPathAttachment(
        string $file,
        AttachmentOptions $options,
    ): bool {
        $expected = self::filterOptions($options);
        return C\any(
            $this->attachments,
            $attachment ==> $attachment['file'] === $file &&
                self::filterOptions($attachment['options']) === $expected,
        );
    }

    // Laravel compares attachment options with array_filter(): only the
    // options that are set.
    private static function filterOptions(
        AttachmentOptions $options,
    ): dict<string, string> {
        $filtered = dict[];
        $as = $options['as'] ?? null;
        if ($as is nonnull && $as !== '') $filtered['as'] = $as;
        $mime = $options['mime'] ?? null;
        if ($mime is nonnull && $mime !== '') $filtered['mime'] = $mime;
        return $filtered;
    }

    // Determine if the mailable has the given envelope attachment.
    private function hasEnvelopeAttachment(
        Attachment $attachment,
        AttachmentOptions $options = shape(),
    ): bool {
        if ($this->envelope() is null) return false;
        return C\any(
            $this->attachments(),
            $attached ==> $attached->toMailAttachment()
                ->isEquivalent($attachment, $options),
        );
    }

    // Attach a file to the message from storage.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function attachFromStorage(
        string $path,
        ?string $name = null,
        AttachmentOptions $options = shape(),
    ): this {
        return $this->attachFromStorageDisk(null, $path, $name, $options);
    }

    // Attach a file to the message from storage.
    public function attachFromStorageDisk(
        ?string $disk,
        string $path,
        ?string $name = null,
        AttachmentOptions $options = shape(),
    ): this {
        $name ??= \basename($path);
        if (
            !C\any(
                $this->diskAttachments,
                $file ==> $file['name'].($file['disk'] ?? '').$file['path'] ===
                    $name.($disk ?? '').$path,
            )
        )
            $this->diskAttachments[] = shape(
                'disk' => $disk,
                'path' => $path,
                'name' => $name,
                'options' => $options,
            );
        return $this;
    }

    // Determine if the mailable has the given attachment from storage.
    public function hasAttachmentFromStorage(
        string $path,
        ?string $name = null,
        AttachmentOptions $options = shape(),
    ): bool {
        return
            $this->hasAttachmentFromStorageDisk(null, $path, $name, $options);
    }

    // Determine if the mailable has the given attachment from a specific
    // storage disk.
    public function hasAttachmentFromStorageDisk(
        ?string $disk,
        string $path,
        ?string $name = null,
        AttachmentOptions $options = shape(),
    ): bool {
        $name ??= \basename($path);
        return C\any(
            $this->diskAttachments,
            $attachment ==> $attachment['disk'] === $disk &&
                $attachment['path'] === $path &&
                $attachment['name'] === $name &&
                $attachment['options'] === $options,
        );
    }

    // Attach in-memory data as an attachment.
    public function attachData(
        string $data,
        string $name,
        AttachmentOptions $options = shape(),
    ): this {
        if (
            !C\any(
                $this->rawAttachments,
                $file ==> $file['name'].$file['data'] === $name.$data,
            )
        )
            $this->rawAttachments[] =
                shape('data' => $data, 'name' => $name, 'options' => $options);
        return $this;
    }

    // Determine if the mailable has the given data as an attachment.
    public function hasAttachedData(
        string $data,
        string $name,
        AttachmentOptions $options = shape(),
    ): bool {
        $expected = self::filterOptions($options);
        return C\any(
            $this->rawAttachments,
            $attachment ==> $attachment['data'] === $data &&
                $attachment['name'] === $name &&
                self::filterOptions($attachment['options']) === $expected,
        );
    }

    // Add a tag header to the message when supported by the underlying
    // transport.
    public function tag(string $value): this {
        $this->tags[] = $value;
        return $this;
    }

    // Determine if the mailable has the given tag.
    public function hasTag(string $value): bool {
        return C\contains($this->tags, $value) ||
            C\contains($this->envelope()?->tags ?? vec[], $value);
    }

    // Add a metadata header to the message when supported by the
    // underlying transport.
    public function metadata(MetadataKey $key, ?arraykey $value = null): this {
        if ($key is string) $this->metadata[$key] = $value ?? '';
        else $this->metadata = Dict\merge($this->metadata, $key);
        return $this;
    }

    // Determine if the mailable has the given metadata.
    public function hasMetadata(string $key, arraykey $value): bool {
        $actual = $this->metadata[$key] ?? null;
        return ($actual is nonnull && $actual === $value) ||
            ($this->envelope()?->hasMetadata($key, (string)$value) ?? false);
    }

    // Assert that the mailable is from the given address.
    public async function assertFrom(
        MailAddresses $address,
        ?string $name = null,
    ): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            $this->hasFrom($address, $name),
            "Email was not from expected address.\nExpected: [".
            $this->formatAssertionRecipient($address, $name).
            "]\nActual: [".
            $this->formatActualRecipients($this->from).
            ']',
        );
        return $this;
    }

    // Assert that the mailable has the given recipient.
    public async function assertTo(
        MailAddresses $address,
        ?string $name = null,
    ): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            $this->hasTo($address, $name),
            "Did not see expected recipient in email 'to' recipients.\nExpected: [".
            $this->formatAssertionRecipient($address, $name).
            "]\nActual: [".
            $this->formatActualRecipients($this->to).
            ']',
        );
        return $this;
    }

    // Assert that the mailable has the given recipient.
    public function assertHasTo(
        MailAddresses $address,
        ?string $name = null,
    ): Awaitable<this> {
        return $this->assertTo($address, $name);
    }

    // Assert that the mailable has the given recipient.
    public async function assertHasCc(
        MailAddresses $address,
        ?string $name = null,
    ): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            $this->hasCc($address, $name),
            "Did not see expected recipient in email 'cc' recipients.\nExpected: [".
            $this->formatAssertionRecipient($address, $name).
            "]\nActual: [".
            $this->formatActualRecipients($this->cc).
            ']',
        );
        return $this;
    }

    // Assert that the mailable has the given recipient.
    public async function assertHasBcc(
        MailAddresses $address,
        ?string $name = null,
    ): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            $this->hasBcc($address, $name),
            "Did not see expected recipient in email 'bcc' recipients.\nExpected: [".
            $this->formatAssertionRecipient($address, $name).
            "]\nActual: [".
            $this->formatActualRecipients($this->bcc).
            ']',
        );
        return $this;
    }

    // Assert that the mailable has the given "reply to" address.
    public async function assertHasReplyTo(
        MailAddresses $address,
        ?string $name = null,
    ): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            $this->hasReplyTo($address, $name),
            "Did not see expected address as email 'reply to' recipient.\nExpected: [".
            $this->formatAssertionRecipient($address, $name).
            "]\nActual: [".
            $this->formatActualRecipients($this->replyTo).
            ']',
        );
        return $this;
    }

    // Format the mailable recipient for display in an assertion message.
    private function formatAssertionRecipient(
        MailAddresses $address,
        ?string $name = null,
    ): string {
        $formatted =
            $address is string ? $address : (\json_encode($address) as string);
        if ($name is nonnull && Str\trim($name) !== '')
            $formatted .= ' ('.$name.')';
        return $formatted;
    }

    // Format actual recipients for display in assertion messages.
    private function formatActualRecipients(
        vec<MailableRecipient> $recipients,
    ): string {
        if (C\is_empty($recipients)) return 'none';
        return Str\join(
            Vec\map($recipients, $recipient ==> {
                $formatted = $recipient['address'];
                $name = $recipient['name'];
                if ($name is nonnull && $name !== '')
                    $formatted .= ' ('.$name.')';
                return $formatted;
            }),
            ', ',
        );
    }

    // Assert that the mailable has the given subject.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public async function assertHasSubject(string $subject): Awaitable<this> {
        await $this->renderForAssertions();
        $actualSubject = $this->subject;
        if ($actualSubject is null || $actualSubject === '')
            $actualSubject = $this->envelope()?->subject;
        if ($actualSubject is null || $actualSubject === '')
            $actualSubject = $this->subjectOrDefault();
        self::assert(
            $this->hasSubject($subject),
            "Email subject does not match expected value.\nExpected: [".
            $subject.
            "]\nActual: [".
            $actualSubject.
            ']',
        );
        return $this;
    }

    // Assert that the given text is present in the HTML email body.
    public async function assertSeeInHtml(
        string $string,
        bool $escape = true,
    ): Awaitable<this> {
        $string = $escape ? self::escape($string) : $string;
        list($html, $_) = await $this->renderForAssertions();
        self::assert(
            Str\contains($html, $string),
            'Did not see expected text ['.$string.'] within email body.',
        );
        return $this;
    }

    // Assert that the given text is not present in the HTML email body.
    public async function assertDontSeeInHtml(
        string $string,
        bool $escape = true,
    ): Awaitable<this> {
        $string = $escape ? self::escape($string) : $string;
        list($html, $_) = await $this->renderForAssertions();
        self::assert(
            !Str\contains($html, $string),
            'Saw unexpected text ['.$string.'] within email body.',
        );
        return $this;
    }

    // Assert that the given text strings are present in order in the HTML
    // email body.
    public async function assertSeeInOrderInHtml(
        vec<string> $strings,
        bool $escape = true,
    ): Awaitable<this> {
        if ($escape) $strings = Vec\map($strings, $s ==> self::escape($s));
        list($html, $_) = await $this->renderForAssertions();
        self::assertSeeInOrder($strings, $html);
        return $this;
    }

    // Assert that the given text is present in the plain-text email body.
    public async function assertSeeInText(string $string): Awaitable<this> {
        list($_, $text) = await $this->renderForAssertions();
        self::assert(
            Str\contains($text, $string),
            'Did not see expected text ['.$string.'] within text email body.',
        );
        return $this;
    }

    // Assert that the given text is not present in the plain-text email
    // body.
    public async function assertDontSeeInText(string $string): Awaitable<this> {
        list($_, $text) = await $this->renderForAssertions();
        self::assert(
            !Str\contains($text, $string),
            'Saw unexpected text ['.$string.'] within text email body.',
        );
        return $this;
    }

    // Assert that the given text strings are present in order in the
    // plain-text email body.
    public async function assertSeeInOrderInText(
        vec<string> $strings,
    ): Awaitable<this> {
        list($_, $text) = await $this->renderForAssertions();
        self::assertSeeInOrder($strings, $text);
        return $this;
    }

    // Assert the mailable has no attachments.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public async function assertHasNoAttachments(): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            C\is_empty($this->attachments),
            'Expected no attachments, but found ['.
            (string)C\count($this->attachments).
            '] file attachment(s).',
        );
        self::assert(
            C\is_empty($this->rawAttachments),
            'Expected no attachments, but found ['.
            (string)C\count($this->rawAttachments).
            '] raw data attachment(s).',
        );
        self::assert(
            C\is_empty($this->diskAttachments),
            'Expected no attachments, but found ['.
            (string)C\count($this->diskAttachments).
            '] storage attachment(s).',
        );
        return $this;
    }

    // Assert the mailable has the given attachment.
    public async function assertHasAttachment(
        AttachmentFile $file,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        AttachmentOptions $options = shape(),
    ): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            $this->hasAttachment($file, $options),
            'Did not find the expected attachment.',
        );
        return $this;
    }

    // Assert the mailable has the given data as an attachment.
    public async function assertHasAttachedData(
        string $data,
        string $name,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        AttachmentOptions $options = shape(),
    ): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            $this->hasAttachedData($data, $name, $options),
            'Did not find the expected attachment.',
        );
        return $this;
    }

    // Assert the mailable has the given attachment from storage.
    public async function assertHasAttachmentFromStorage(
        string $path,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $name = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        AttachmentOptions $options = shape(),
    ): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            $this->hasAttachmentFromStorage($path, $name, $options),
            'Did not find the expected attachment.',
        );
        return $this;
    }

    // Assert the mailable has the given attachment from a specific storage
    // disk.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function assertHasAttachmentFromStorageDisk(
        ?string $disk,
        string $path,
        ?string $name = null,
        AttachmentOptions $options = shape(),
    ): Awaitable<this> {
        await $this->renderForAssertions();
        self::assert(
            $this->hasAttachmentFromStorageDisk($disk, $path, $name, $options),
            'Did not find the expected attachment.',
        );
        return $this;
    }

    // Assert that the mailable has the given tag.
    public async function assertHasTag(string $tag): Awaitable<this> {
        await $this->renderForAssertions();
        $actualTags =
            Vec\concat($this->tags, $this->envelope()?->tags ?? vec[]);
        self::assert(
            $this->hasTag($tag),
            "Did not see expected tag in email tags.\nExpected: [".
            $tag.
            "]\nActual: [".
            (C\is_empty($actualTags) ? 'none' : Str\join($actualTags, ', ')).
            ']',
        );
        return $this;
    }

    // Assert that the mailable has the given metadata.
    public async function assertHasMetadata(
        string $key,
        arraykey $value,
    ): Awaitable<this> {
        await $this->renderForAssertions();
        $actualMetadata =
            Dict\merge($this->metadata, $this->envelope()?->metadata ?? dict[]);
        $actualValue = $actualMetadata[$key] ?? null;
        $actualString = $actualValue is nonnull
            ? '['.$key.'] => ['.(string)$actualValue.']'
            : 'key ['.$key.'] not found';
        self::assert(
            $this->hasMetadata($key, $value),
            "Email metadata does not match expected value.\nExpected: [".
            $key.
            '] => ['.
            (string)$value.
            "]\nActual: ".
            $actualString,
        );
        return $this;
    }

    private static function assert(bool $condition, string $message): void {
        invariant($condition, '%s', $message);
    }

    private static function assertSeeInOrder(
        vec<string> $strings,
        string $content,
    ): void {
        // Laravel's SeeInOrder constraint compares entity-decoded strings
        // and skips empty values.
        $decoded = \html_entity_decode($content, \ENT_QUOTES, 'UTF-8');
        $position = 0;
        foreach ($strings as $string) {
            if ($string === '') continue;
            $value = \html_entity_decode($string, \ENT_QUOTES, 'UTF-8');
            $found = Str\search($decoded, $value, $position);
            self::assert(
                $found is nonnull,
                'Failed asserting that \''.
                $content.
                '\' contains "'.
                $string.
                '" in specified order.',
            );
            $position = ($found ?? 0) + Str\length($value);
        }
    }

    // Laravel's EncodedHtmlString::convert($value, withQuote: true).
    private static function escape(string $value): string {
        return \htmlspecialchars(
            $value,
            \ENT_QUOTES | \ENT_SUBSTITUTE,
            'UTF-8',
            true,
        );
    }

    // Render the HTML and plain-text version of the mailable into views
    // for assertions.
    protected async function renderForAssertions(
    ): Awaitable<(string, string)> {
        $rendered = $this->assertionableRenderStrings;
        if ($rendered is nonnull) return $rendered;
        await $this->prepareMailableForDelivery();
        $views = $this->buildView();
        $data = $this->buildViewData();
        $html = await self::renderer()->render($views, $data);
        $textView = $views['text'] ?? null;
        $text = '';
        if ($textView is nonnull)
            $text = await self::renderer()
                ->render(shape('text' => $textView), $data);
        $rendered = tuple($html, $text);
        $this->assertionableRenderStrings = $rendered;
        return $rendered;
    }

    // Prepare the mailable instance for delivery.
    protected async function prepareMailableForDelivery(): Awaitable<void> {
        await $this->build();
        $this->ensureHeadersAreHydrated();
        $this->ensureEnvelopeIsHydrated();
        $this->ensureContentIsHydrated();
        $this->ensureAttachmentsAreHydrated();
    }

    // Build the message; subclasses may override it, as Laravel's build().
    protected async function build(): Awaitable<void> {}

    // The message envelope; subclasses may override it.
    public function envelope(): ?Envelope {
        return null;
    }

    // The message content definition; subclasses may override it.
    public function content(): ?Content {
        return null;
    }

    // The attachments for the message; subclasses may override it.
    public function attachments(): vec<Attachable> {
        return vec[];
    }

    // The message headers; subclasses may override it.
    public function headers(): ?Headers {
        return null;
    }

    // Ensure the mailable's headers are hydrated from the "headers" method.
    private function ensureHeadersAreHydrated(): void {
        $headers = $this->headers();
        if ($headers is null) return;
        $this->withSymfonyMessage((Email $message) ==> {
            $messageId = $headers->messageId;
            if ($messageId is nonnull && $messageId !== '')
                $message->getHeaders()->addIdHeader('Message-Id', $messageId);
            if (C\count($headers->references) > 0)
                $message->getHeaders()
                    ->addTextHeader('References', $headers->referencesString());
            foreach ($headers->text as $key => $value)
                $message->getHeaders()->addTextHeader($key, $value);
        });
    }

    // Ensure the mailable's "envelope" data is hydrated from the
    // "envelope" method.
    private function ensureEnvelopeIsHydrated(): void {
        $envelope = $this->envelope();
        if ($envelope is null) return;
        $from = $envelope->from;
        if ($from is nonnull) $this->from($from->address, $from->name);
        foreach ($envelope->to as $address)
            $this->to($address->address, $address->name);
        foreach ($envelope->cc as $address)
            $this->cc($address->address, $address->name);
        foreach ($envelope->bcc as $address)
            $this->bcc($address->address, $address->name);
        foreach ($envelope->replyTo as $address)
            $this->replyTo($address->address, $address->name);
        $subject = $envelope->subject;
        if ($subject is nonnull && $subject !== '') $this->subject($subject);
        foreach ($envelope->tags as $tag)
            $this->tag($tag);
        foreach ($envelope->metadata as $key => $value)
            $this->metadata($key, $value);
        foreach ($envelope->using as $callback)
            $this->withSymfonyMessage($callback);
    }

    // Ensure the mailable's content is hydrated from the "content" method.
    private function ensureContentIsHydrated(): void {
        $content = $this->content();
        if ($content is null) return;
        $view = $content->view;
        if ($view is nonnull) $this->view($view);
        $html = $content->html;
        if ($html is nonnull) $this->view($html);
        $text = $content->text;
        if ($text is nonnull) $this->text($text);
        $htmlString = $content->htmlString;
        if ($htmlString is nonnull && $htmlString !== '')
            $this->html($htmlString);
        foreach ($content->with as $key => $value)
            $this->with($key, $value);
    }

    // Ensure the mailable's attachments are hydrated from the
    // "attachments" method.
    private function ensureAttachmentsAreHydrated(): void {
        foreach ($this->attachments() as $attachment)
            $this->attach($attachment);
    }

    // Determine if the mailable will be sent by the given mailer.
    public function usesMailer(?string $mailer): bool {
        return $this->mailer === $mailer;
    }

    // Set the name of the mailer that should send the message.
    public function mailer(?string $mailer): this {
        $this->mailer = $mailer;
        return $this;
    }

    // Register a callback to be called with the Symfony message instance.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function withSymfonyMessage(MailableCallback $callback): this {
        $this->callbacks[] = $callback;
        return $this;
    }

    // Register a callback to be called while building the view data.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function buildViewDataUsing(
        (function(Mailable): dict<string, mixed>) $callback,
    ): void {
        static::$viewDataCallback = $callback;
    }

    // Set the desired queue for the job (Laravel's Queueable).
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function onQueue(?string $queue): this {
        $this->queue = $queue;
        return $this;
    }

    // Set the desired connection for the job (Laravel's Queueable).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function onConnection(?string $connection): this {
        $this->connection = $connection;
        return $this;
    }

    // Set the desired delay in seconds for the job (Laravel's Queueable).
    private function delay(?int $delay): this {
        $this->delay = $delay;
        return $this;
    }

    /**
     * Hack-only: prepare the mailable for the queue. Builds it, renders its
     * views and runs its message callbacks on a scratch message, keeping
     * the headers, priority and parts they set. Storage attachments stay
     * references for the worker to read.
     */
    public async function prepareForQueue(): Awaitable<QueuedMailable> {
        await $this->prepareMailableForDelivery();
        $views = $this->buildView();
        $scratch = new Message(new Email());
        $data = $this->buildViewData();
        $data['mailer'] = $this->mailer;
        $data['message'] = $scratch;
        $htmlView = $views['html'] ?? null;
        $textView = $views['text'] ?? null;
        $html = null;
        if ($htmlView is nonnull) $html = await $htmlView($data);
        $text = null;
        if ($textView is nonnull) $text = await $textView($data);
        $this->runCallbacks($scratch);
        $email = $scratch->getSymfonyMessage();
        $priority = $email->getPriority();
        return shape(
            'class' => static::class,
            'mailer' => $this->mailer,
            'locale' => $this->locale,
            'from' => $this->from,
            'to' => $this->to,
            'cc' => $this->cc,
            'bcc' => $this->bcc,
            'replyTo' => $this->replyTo,
            'subject' => $this->subjectOrDefault(),
            'html' => $html,
            'text' => $text,
            'attachments' => $this->attachments,
            'rawAttachments' => Vec\map(
                $this->rawAttachments,
                $attachment ==> {
                    $attachment['data'] = \base64_encode($attachment['data']);
                    return $attachment;
                },
            ),
            'diskAttachments' => $this->diskAttachments,
            'tags' => $this->tags,
            'metadata' => $this->metadata,
            'headers' => Vec\map(
                $email->getHeaders()->all(),
                $header ==>
                    tuple($header->getName(), $header->getBodyAsString()),
            ),
            'priority' =>
                $priority === Email::PRIORITY_NORMAL ? null : $priority,
            'parts' => Vec\map(
                $email->getAttachments(),
                $part ==> shape(
                    'data' => \base64_encode($part->getBody()),
                    'name' => $part->getFilename(),
                    'type' => $part->getContentType(),
                    'inline' => $part->getDisposition() === 'inline',
                    'cid' =>
                        $part->hasContentId() ? $part->getContentId() : null,
                ),
            ),
        );
    }

    // Hack-only: a mailable that sends what prepareForQueue() kept.
    public static function fromQueue(QueuedMailable $queued): Mailable {
        $mailable = new Mailable();
        $mailable->mailer = $queued['mailer'];
        $mailable->locale = $queued['locale'];
        $mailable->from = $queued['from'];
        $mailable->to = $queued['to'];
        $mailable->cc = $queued['cc'];
        $mailable->bcc = $queued['bcc'];
        $mailable->replyTo = $queued['replyTo'];
        $mailable->subject = $queued['subject'];
        $html = $queued['html'];
        if ($html is nonnull) $mailable->html($html);
        $text = $queued['text'];
        if ($text is nonnull) $mailable->textView = async $_ ==> $text;
        $mailable->attachments = $queued['attachments'];
        foreach ($queued['rawAttachments'] as $attachment) {
            $attachment['data'] = self::decode($attachment['data']);
            $mailable->rawAttachments[] = $attachment;
        }
        $mailable->diskAttachments = $queued['diskAttachments'];
        $mailable->tags = $queued['tags'];
        $mailable->metadata = $queued['metadata'];
        $headers = $queued['headers'];
        $priority = $queued['priority'];
        $parts = $queued['parts'];
        $mailable->withSymfonyMessage((Email $message) ==> {
            foreach ($headers as list($name, $value))
                $message->getHeaders()->addTextHeader($name, $value);
            if ($priority is nonnull) $message->priority($priority);
            foreach ($parts as $part) {
                $data = new DataPart(
                    self::decode($part['data']),
                    $part['name'],
                    $part['type'],
                );
                if ($part['inline']) $data->asInline();
                $cid = $part['cid'];
                if ($cid is nonnull) $data->setContentId($cid);
                $message->addPart($data);
            }
        });
        return $mailable;
    }

    private static function decode(string $data): string {
        $bytes = \base64_decode($data, true);
        invariant($bytes is string, 'Invalid queued mail attachment');
        return $bytes;
    }
}
