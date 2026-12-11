namespace Illuminate\Notifications\Messages;

use namespace HH\Lib\{Dict, Vec};
use type Illuminate\Contracts\Mail\{Attachable, MailView, MailViews};
use type Illuminate\Mail\AttachmentOptions;

// An address, a list of addresses, or a dict of [name => address].
case type MailMessageAddresses = string | vec<string> | dict<string, string>;

// What attach() takes: a path or an attachable.
case type MailMessageAttachment = string | Attachable;

/**
 * Laravel's notification mail message. Hack differences:
 * - Views are MailView callbacks (see Contracts\Mail\Mailer): view() and
 *   text() take callbacks, not view names.
 * - There is no Markdown mail. Without a view, the message renders Laravel's
 *   notifications::email layout (greeting, lines, action button, salutation
 *   and subcopy) as XHP HTML and as plain text lines (see
 *   HackCompat\Notifications\NotificationMail). markdown() names a view in
 *   the container's view factory instead, rendered with data(); template()
 *   and theme() are recorded and otherwise unused.
 * - Addresses are [address, name] tuples. Storage attachments are read
 *   through the container's filesystem manager when the mail channel
 *   sends the message, as disk reads are asynchronous. withSymfonyMessage() callbacks receive the HackCompat MIME
 *   Email that stands in for Symfony's.
 * - render() is asynchronous.
 */
final class MailMessage extends SimpleMessage {
    use \Illuminate\Support\Traits\Conditionable;

    // The views for the message (Laravel's view name or html/text array).
    public ?MailViews $view = null;

    // The view data for the message.
    public dict<string, mixed> $viewData = dict[];

    // The Markdown template to render (if applicable).
    public ?string $markdown = 'notifications::email';

    // The current theme being used when generating emails.
    public ?string $theme = null;

    // The "from" information for the message.
    public ?(string, ?string) $from = null;

    // The "reply to" information for the message.
    public vec<(string, ?string)> $replyTo = vec[];

    // The "cc" information for the message.
    public vec<(string, ?string)> $cc = vec[];

    // The "bcc" information for the message.
    public vec<(string, ?string)> $bcc = vec[];

    // The attachments for the message.
    public vec<shape('file' => string, 'options' => AttachmentOptions)>
        $attachments = vec[];

    // The raw attachments for the message.
    public vec<shape(
        'data' => string,
        'name' => string,
        'options' => AttachmentOptions,
    )> $rawAttachments = vec[];

    // The storage attachments, read when the channel sends the message.
    public vec<shape(
        'disk' => ?string,
        'path' => string,
        'name' => string,
        'options' => AttachmentOptions,
    )> $diskAttachments = vec[];

    // The tags for the message.
    public vec<string> $tags = vec[];

    // The metadata for the message.
    public dict<string, string> $metadata = dict[];

    // Priority level of the message.
    public ?int $priority = null;

    // The callbacks for the message.
    public vec<(function(\HackCompat\Mime\Email): void)> $callbacks = vec[];

    // Set the view for the mail message.
    public function view(
        MailView $view,
        dict<string, mixed> $data = dict[],
    ): this {
        $this->view = shape('html' => $view);
        $this->viewData = $data;
        $this->markdown = null;
        return $this;
    }

    // Set the plain text view for the mail message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function text(
        MailView $textView,
        dict<string, mixed> $data = dict[],
    ): this {
        $views = shape('text' => $textView);
        $html = ($this->view ?? shape())['html'] ?? null;
        if ($html is nonnull) $views['html'] = $html;
        $this->view = $views;
        $this->viewData = $data;
        $this->markdown = null;
        return $this;
    }

    // Set the Markdown template for the notification.
    public function markdown(
        string $view,
        dict<string, mixed> $data = dict[],
    ): this {
        $this->markdown = $view;
        $this->viewData = $data;
        $this->view = null;
        return $this;
    }

    // Set the default markdown template.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function template(string $template): this {
        $this->markdown = $template;
        return $this;
    }

    // Set the theme to use with the Markdown template.
    public function theme(string $theme): this {
        $this->theme = $theme;
        return $this;
    }

    // Set the from address for the mail message.
    public function from(string $address, ?string $name = null): this {
        $this->from = tuple($address, $name);
        return $this;
    }

    // Set the "reply to" address of the message.
    public function replyTo(
        MailMessageAddresses $address,
        ?string $name = null,
    ): this {
        if ($address is string) $this->replyTo[] = tuple($address, $name);
        else
            $this->replyTo =
                Vec\concat($this->replyTo, $this->parseAddresses($address));
        return $this;
    }

    // Set the cc address for the mail message.
    public function cc(
        MailMessageAddresses $address,
        ?string $name = null,
    ): this {
        if ($address is string) $this->cc[] = tuple($address, $name);
        else $this->cc = Vec\concat($this->cc, $this->parseAddresses($address));
        return $this;
    }

    // Set the bcc address for the mail message.
    public function bcc(
        MailMessageAddresses $address,
        ?string $name = null,
    ): this {
        if ($address is string) $this->bcc[] = tuple($address, $name);
        else
            $this->bcc =
                Vec\concat($this->bcc, $this->parseAddresses($address));
        return $this;
    }

    // Attach a file to the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function attach(
        MailMessageAttachment $file,
        AttachmentOptions $options = shape(),
    ): this {
        if ($file is Attachable) {
            $attachment = $file->toMailAttachment();
            $as = $options['as'] ?? $attachment->as;
            $mime = $options['mime'] ?? $attachment->mime;
            $attachment->attachWith(
                ($path, $_) ==> {
                    $this->attachments[] = shape(
                        'file' => $path,
                        'options' => shape('as' => $as, 'mime' => $mime),
                    );
                },
                ($data, $_) ==> {
                    if ($as is null)
                        throw new \RuntimeException(
                            'Attachment requires a filename to be specified.',
                        );
                    $this->rawAttachments[] = shape(
                        'data' => $data(),
                        'name' => $as,
                        'options' => shape('mime' => $mime),
                    );
                },
                ($disk, $path, $_) ==> {
                    $this->attachFromStorageDisk(
                        $disk,
                        $path,
                        $as,
                        shape('mime' => $mime),
                    );
                },
            );
            return $this;
        }
        $this->attachments[] = shape('file' => $file, 'options' => $options);
        return $this;
    }

    // Attach multiple files to the message: paths and attachables, or
    // [path => options] entries.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function attachMany(dict<arraykey, mixed> $files): this {
        foreach ($files as $file => $options) {
            if ($file is int) {
                if ($options is string) $this->attach($options);
                else $this->attach($options as Attachable);
            } else {
                $this->attach($file, $options as AttachmentOptions);
            }
        }
        return $this;
    }

    // Attach in-memory data as an attachment.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    // Attach a file to the message from the default storage disk.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function attachFromStorage(
        string $path,
        ?string $name = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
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
        $this->diskAttachments[] = shape(
            'disk' => $disk,
            'path' => $path,
            'name' => $name ?? \basename($path),
            'options' => $options,
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function attachData(
        string $data,
        string $name,
        AttachmentOptions $options = shape(),
    ): this {
        $this->rawAttachments[] =
            shape('data' => $data, 'name' => $name, 'options' => $options);
        return $this;
    }

    // Add a tag header to the message when supported by the underlying transport.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function tag(string $value): this {
        $this->tags[] = $value;
        return $this;
    }

    // Add a metadata header to the message when supported by the underlying transport.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function metadata(string $key, string $value): this {
        $this->metadata[$key] = $value;
        return $this;
    }

    // Set the priority of this message.
    public function priority(int $level): this {
        $this->priority = $level;
        return $this;
    }

    // Get the data array for the mail message.
    public function data(): dict<string, mixed> {
        return Dict\merge($this->toArray(), $this->viewData);
    }

    // Parse the multi-address array into the necessary format.
    protected function parseAddresses(
        MailMessageAddresses $value,
    ): vec<(string, ?string)> {
        if ($value is string) return vec[tuple($value, null)];
        if ($value is vec<_>)
            return Vec\map($value, $address ==> tuple($address, null));
        $parsed = vec[];
        foreach ($value as $name => $address)
            $parsed[] =
                tuple($address, \is_numeric($name) ? null : (string)$name);
        return $parsed;
    }

    // Render the mail notification message into an HTML string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function render(): Awaitable<string> {
        $html = ($this->view ?? shape())['html'] ?? null;
        if ($html is nonnull) return await $html($this->data());
        return await \HackCompat\Notifications\NotificationMail::html(
            $this->markdown,
            $this->data(),
        );
    }

    // Register a callback to be called with the Symfony message instance.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withSymfonyMessage(
        (function(\HackCompat\Mime\Email): void) $callback,
    ): this {
        $this->callbacks[] = $callback;
        return $this;
    }

}
