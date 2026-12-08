namespace Illuminate\Mail;

use type Illuminate\Contracts\Mail\Attachable;

// Laravel's ['as' => ..., 'mime' => ...] attachment options.
type AttachmentOptions = shape(?'as' => ?string, ?'mime' => ?string);

// What attach() and hasAttachment() take: a path, or an attachable.
case type AttachmentFile = string | Attachable;

// The objects an attachment attaches itself to.
case type AttachmentTarget = Mailable | Message;

/**
 * Laravel's attachment. It keeps its source (a path or URL, a data
 * callback, or a storage disk and path) instead of a resolver closure, so
 * attachWith() can return any type. A storage attachment reads the disk
 * when the mail is built, so attachWith() takes a third strategy for it;
 * mailables attach it with attachFromStorageDisk(). The attachment is its
 * own Attachable, so the methods that take either need one type. Macros
 * are not ported.
 */
<<__ConsistentConstruct>>
/* HAKANA_IGNORE[MissingFinalOrAbstract] Mailables\Attachment extends it. */
class Attachment implements Attachable {
    public ?string $as = null;
    public ?string $mime = null;
    private ?string $path = null;
    private ?(function(): string) $data = null;
    private ?(?string, string) $storage = null;

    private function __construct() {}

    // Create a mail attachment from a path.
    <<__NeedsConcrete>>
    public static function fromPath(string $path): this {
        $attachment = new static();
        $attachment->path = $path;
        return $attachment;
    }

    // Create a mail attachment from a URL.
    <<__NeedsConcrete>>
    public static function fromUrl(string $url): this {
        if (!\Illuminate\Support\Str::isUrl($url, vec['http', 'https'])) {
            throw new \InvalidArgumentException(
                'Attachment URLs must use the http or https scheme.',
            );
        }
        return static::fromPath($url);
    }

    // Create a mail attachment from in-memory data.
    <<__NeedsConcrete>>
    public static function fromData(
        (function(): string) $data,
        ?string $name = null,
    ): this {
        $attachment = new static();
        $attachment->data = $data;
        return $attachment->as($name);
    }

    // Create a mail attachment from an uploaded file.
    <<__NeedsConcrete>>
    public static function fromUploadedFile(
        \Illuminate\Http\UploadedFile $file,
    ): this {
        return static::fromData(() ==> $file->get())
            ->as($file->getClientOriginalName())
            ->withMime($file->getMimeType());
    }

    // Create a mail attachment from a file in the default storage disk.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    <<__NeedsConcrete>>
    public static function fromStorage(string $path): this {
        return static::fromStorageDisk(null, $path);
    }

    // Create a mail attachment from a file in the specified storage disk.
    <<__NeedsConcrete>>
    public static function fromStorageDisk(?string $disk, string $path): this {
        $attachment = new static();
        $attachment->storage = tuple($disk, $path);
        return $attachment;
    }

    // Create a mail attachment from a file on the default cloud disk.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    <<__NeedsConcrete>>
    public static function fromCloudStorage(string $path): this {
        return static::fromStorageDisk(
            \Illuminate\Support\Facades\Storage::getDefaultCloudDriver(),
            $path,
        );
    }

    // Set the attached file's filename.
    public function as(?string $name): this {
        $this->as = $name;
        return $this;
    }

    // Set the attached file's mime type.
    public function withMime(?string $mime): this {
        $this->mime = $mime;
        return $this;
    }

    public function toMailAttachment(): Attachment {
        return $this;
    }

    /**
     * Attach the attachment with the strategy for its source. A storage
     * attachment without a storage strategy throws.
     */
    public function attachWith<T>(
        (function(string, Attachment): T) $pathStrategy,
        (function((function(): string), Attachment): T) $dataStrategy,
        ?(function(?string, string, Attachment): T) $storageStrategy = null,
    ): T {
        $path = $this->path;
        if ($path is nonnull) return $pathStrategy($path, $this);
        $data = $this->data;
        if ($data is nonnull) return $dataStrategy($data, $this);
        list($disk, $file) = $this->storage as nonnull;
        if ($storageStrategy is null) {
            throw new \RuntimeException(
                'Storage attachments can only be attached to a mailable.',
            );
        }
        return $storageStrategy($disk, $file, $this);
    }

    // Attach this attachment to the given mailable or message.
    public function attachTo(
        AttachmentTarget $mail,
        AttachmentOptions $options = shape(),
    ): void {
        $as = $options['as'] ?? $this->as;
        $mime = $options['mime'] ?? $this->mime;
        $this->attachWith(
            ($path, $_) ==> {
                $files = shape('as' => $as, 'mime' => $mime);
                if ($mail is Mailable) $mail->attach($path, $files);
                else $mail->attach($path, $files);
            },
            ($data, $_) ==> {
                if ($as is null) {
                    throw new \RuntimeException(
                        'Attachment requires a filename to be specified.',
                    );
                }
                if ($mail is Mailable)
                    $mail->attachData($data(), $as, shape('mime' => $mime));
                else $mail->attachData($data(), $as, shape('mime' => $mime));
            },
            ($disk, $path, $_) ==> {
                if (!($mail is Mailable)) {
                    throw new \RuntimeException(
                        'Storage attachments can only be attached to a mailable.',
                    );
                }
                $options = $mime is null ? shape() : shape('mime' => $mime);
                $mail->attachFromStorageDisk($disk, $path, $as, $options);
            },
        );
    }

    // Determine if the given attachment is equivalent to this attachment.
    public function isEquivalent(
        Attachment $attachment,
        AttachmentOptions $options = shape(),
    ): bool {
        $as = $options['as'] ?? $attachment->as;
        $mime = $options['mime'] ?? $attachment->mime;
        return $this->as === $as &&
            $this->mime === $mime &&
            $this->source() === $attachment->source();
    }

    private function source(): (?string, ?string, ?(?string, string)) {
        $data = $this->data;
        return
            tuple($this->path, $data is null ? null : $data(), $this->storage);
    }
}
