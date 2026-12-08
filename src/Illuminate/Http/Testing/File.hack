namespace Illuminate\Http\Testing;

use type Illuminate\Http\UploadedFile;

// Laravel's fake upload over a temporary file, which FileFactory makes.
// The file's handle is kept, as Laravel keeps its tmpfile() handle.
final class File extends UploadedFile {
    public ?int $sizeToReport = null;
    public ?string $mimeTypeToReport = null;
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API; holds the temporary file open. */
    public resource $tempFile;

    public function __construct(public string $name, resource $tempFile) {
        $this->tempFile = $tempFile;
        parent::__construct(
            self::temporaryPath($tempFile),
            $name,
            MimeType::from($name),
            null,
            true,
        );
    }

    // The path of the temporary file.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function tempFilePath(): string {
        return self::temporaryPath($this->tempFile);
    }

    private static function temporaryPath(resource $file): string {
        return (
            dict(\stream_get_meta_data($file) as KeyedContainer<_, _>)['uri'] ??
            ''
        ) as string;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function create(string $name, int $kilobytes = 0): File {
        return (new FileFactory())->create($name, $kilobytes);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function createWithContent(
        string $name,
        string $content,
    ): File {
        return (new FileFactory())->createWithContent($name, $content);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function image(
        string $name,
        int $width = 10,
        int $height = 10,
    ): File {
        return (new FileFactory())->image($name, $width, $height);
    }

    // Reports the given size in kilobytes rather than the file's.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function size(int $kilobytes): this {
        $this->sizeToReport = $kilobytes * 1024;
        return $this;
    }

    <<__Override>>
    public function getSize(): int {
        $size = $this->sizeToReport;
        return $size is nonnull && $size !== 0 ? $size : parent::getSize();
    }

    // Reports the given MIME type rather than the name's.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function mimeType(string $mimeType): this {
        $this->mimeTypeToReport = $mimeType;
        return $this;
    }

    <<__Override>>
    public function getMimeType(): string {
        $type = $this->mimeTypeToReport;
        return $type is nonnull && $type !== ''
            ? $type
            : MimeType::from($this->name);
    }
}
