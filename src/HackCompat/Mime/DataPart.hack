namespace HackCompat\Mime;

use namespace HH\Lib\{C, SecureRandom, Str};

/**
 * Symfony Mime's DataPart: an attachment or inline part with bytes or a
 * file path. A path is read when the body is needed, and its content type
 * is guessed from the extension when none is given.
 */
final class DataPart {
    private string $disposition = 'attachment';
    private ?string $cid = null;
    private string $contentType;

    public function __construct(
        private ?string $body,
        private ?string $filename = null,
        ?string $contentType = null,
        private ?string $path = null,
    ) {
        $this->contentType = $contentType ?? 'application/octet-stream';
    }

    public static function fromPath(
        string $path,
        ?string $name = null,
        ?string $contentType = null,
    ): DataPart {
        $basename = \basename($path);
        return new DataPart(
            null,
            $name ?? $basename,
            $contentType ?? self::guess($basename),
            $path,
        );
    }

    private static function guess(string $filename): string {
        $dot = Str\search_last($filename, '.');
        if ($dot is null) return 'application/octet-stream';
        $types = MimeTypes::getDefault()
            ->getMimeTypes(Str\slice($filename, $dot + 1));
        return C\first($types) ?? 'application/octet-stream';
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the part. */
    public function asInline(): this {
        $this->disposition = 'inline';
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the part. */
    public function setContentId(string $cid): this {
        $this->cid = $cid;
        return $this;
    }

    public function getContentId(): string {
        $cid = $this->cid;
        if ($cid is null) {
            $cid = \bin2hex(SecureRandom\string(16)).'@symfony';
            $this->cid = $cid;
        }
        return $cid;
    }

    public function hasContentId(): bool {
        return $this->cid is nonnull;
    }

    public function getDisposition(): string {
        return $this->disposition;
    }

    public function getFilename(): ?string {
        return $this->filename;
    }

    public function getContentType(): string {
        return $this->contentType;
    }

    // The raw bytes.
    public function getBody(): string {
        $body = $this->body;
        if ($body is nonnull) return $body;
        $path = $this->path as nonnull;
        $contents = \file_get_contents($path);
        if (!($contents is string)) {
            throw new \InvalidArgumentException(
                'File "'.$path.'" does not exist or is not readable.',
            );
        }
        $this->body = $contents;
        return $contents;
    }

    // The body as base64 in 76-character lines.
    public function bodyToString(): string {
        return Str\strip_suffix(
            \chunk_split(\base64_encode($this->getBody()), 76, "\r\n")
                as string,
            "\r\n",
        );
    }

    public function getPreparedHeaders(): Headers {
        $headers = new Headers();
        $filename = $this->filename;
        $headers->addParameterizedHeader(
            'Content-Type',
            $this->contentType,
            $filename is null ? dict[] : dict['name' => $filename],
        );
        $headers->addTextHeader('Content-Transfer-Encoding', 'base64');
        $headers->addParameterizedHeader(
            'Content-Disposition',
            $this->disposition,
            $filename is null
                ? dict[]
                : dict['name' => $filename, 'filename' => $filename],
        );
        $cid = $this->cid;
        if ($cid is nonnull) $headers->addIdHeader('Content-ID', $cid);
        return $headers;
    }

    public function toString(): string {
        return $this->getPreparedHeaders()->toString().
            "\r\n".
            $this->bodyToString();
    }
}
