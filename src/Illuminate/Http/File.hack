namespace Illuminate\Http;

use namespace HH\Lib\C;

/**
 * Laravel's Illuminate\Http\File: a file on the local disk, which
 * putFile() and putFileAs() store. Laravel's extends Symfony's File, which
 * is not ported; this class carries the Symfony methods FileHelpers and
 * the filesystem use. As Symfony's, the constructor throws when the path
 * is not a file, unless $checkPath is false.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's File is open to subclasses. */
class File {
    use FileHelpers;

    public function __construct(private string $path, bool $checkPath = true) {
        if ($checkPath && !\is_file($path))
            throw new \Illuminate\Contracts\Filesystem\FileNotFoundException(
                'The file "'.$path.'" does not exist',
            );
    }

    // Move the file to a new location, under its own name or the given
    // one, and return the moved file (Symfony's File::move()).
    public function move(
        string $directory,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $name = null,
    ): File {
        return new File(
            \HackCompat\Http\FileMover::move(
                $this->path,
                $directory,
                $name,
                false,
            ),
            false,
        );
    }

    // The path the file was created with.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getPathname(): string {
        return $this->path;
    }

    // The base name of the file.
    public function getFilename(): string {
        return \basename($this->path);
    }

    // The extension of the file name.
    public function getExtension(): string {
        $extension = \pathinfo($this->path, \PATHINFO_EXTENSION);
        return $extension is string ? $extension : '';
    }

    // The absolute path, or the path as given when it does not resolve.
    public function getRealPath(): string {
        $real = \realpath($this->path);
        return $real is string ? $real : $this->path;
    }

    // The size of the file in bytes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getSize(): int {
        $size = \filesize($this->path);
        invariant($size is int && $size >= 0, 'Cannot read file size');
        return $size;
    }

    // The MIME type detected from the file's contents.
    public function getMimeType(): string {
        return \HackCompat\Mime\MimeTypes::guessMimeType($this->path);
    }

    // The first extension Symfony's MIME table lists for the file's
    // detected type.
    public function guessExtension(): ?string {
        return C\first(
            \HackCompat\Mime\MimeTypes::getDefault()
                ->getExtensions($this->getMimeType()),
        );
    }
}
